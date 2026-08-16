import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../scrcpy_video_view_platform_interface.dart';
import 'models.dart';

typedef DirectLogCallback = void Function(String line);
typedef DirectSizeCallback = void Function(int width, int height);
typedef DirectErrorCallback = void Function(Object error);

class ScrcpyVideoPacketHeader {
  const ScrcpyVideoPacketHeader({
    required this.presentationTimeUs,
    required this.packetSize,
    required this.isConfig,
    required this.isKeyFrame,
  });

  static const _configFlag = 1 << 63;
  static const _keyFrameFlag = 1 << 62;
  static const _ptsMask = _keyFrameFlag - 1;

  final int presentationTimeUs;
  final int packetSize;
  final bool isConfig;
  final bool isKeyFrame;

  factory ScrcpyVideoPacketHeader.parse(Uint8List bytes) {
    if (bytes.length != 12) {
      throw const FormatException(
        'A scrcpy frame header must contain 12 bytes',
      );
    }
    final data = ByteData.sublistView(bytes);
    final ptsAndFlags = data.getUint64(0, Endian.big);
    return ScrcpyVideoPacketHeader(
      presentationTimeUs: ptsAndFlags & _ptsMask,
      packetSize: data.getUint32(8, Endian.big),
      isConfig: ptsAndFlags & _configFlag != 0,
      isKeyFrame: ptsAndFlags & _keyFrameFlag != 0,
    );
  }
}

class DirectScrcpyClient {
  DirectScrcpyClient({
    required this.adbPath,
    required this.scrcpyPath,
    required this.serial,
    required this.textureId,
    required this.configuration,
    required this.platform,
    required this.onLog,
    required this.onSize,
    required this.onError,
  });

  static const _h264CodecId = 0x68323634;
  static const _remoteServerPath =
      '/data/local/tmp/scrcpy-video-view-server.jar';

  final String adbPath;
  final String scrcpyPath;
  final String serial;
  final int textureId;
  final ScrcpyVideoConfiguration configuration;
  final ScrcpyVideoPlatform platform;
  final DirectLogCallback onLog;
  final DirectSizeCallback onSize;
  final DirectErrorCallback onError;

  Process? _serverProcess;
  Socket? _socket;
  int? _forwardPort;
  bool _running = false;

  Future<void> start() async {
    if (_running) return;
    _running = true;
    String? version;
    try {
      version = await _scrcpyVersion();
      final serverPath = _findServerBinary();
      await _removeStaleForwards();
      final scid = 0x5cf10000 | Random.secure().nextInt(0x10000);
      final scidHex = scid.toRadixString(16).padLeft(8, '0');
      final socketName = 'scrcpy_$scidHex';

      onLog('Attempting stream with scrcpy $version');
      onLog('Pushing the installed scrcpy server');
      await _runAdb([
        'push',
        serverPath,
        _remoteServerPath,
      ], failureMessage: 'Could not push the scrcpy server');
      final forward = await _runAdb([
        'forward',
        'tcp:0',
        'localabstract:$socketName',
      ], failureMessage: 'Could not create the adb video tunnel');
      final port = int.tryParse('${forward.stdout}'.trim());
      if (port == null) {
        throw const ScrcpyVideoException(
          ScrcpyVideoErrorCode.adbCommandFailed,
          'adb did not return the forwarded TCP port',
        );
      }
      _forwardPort = port;
      await platform.registerSessionCleanup(
        adbPath: adbPath,
        serial: serial,
        forwardPort: port,
      );

      _serverProcess = await Process.start(adbPath, [
        '-s',
        serial,
        'shell',
        'CLASSPATH=$_remoteServerPath',
        'app_process',
        '/',
        'com.genymobile.scrcpy.Server',
        version,
        'scid=$scidHex',
        'tunnel_forward=true',
        'audio=false',
        'control=false',
        'cleanup=false',
        'send_device_meta=false',
        'video_codec=h264',
        'video_bit_rate=${configuration.videoBitRate}',
        'max_fps=${configuration.maxFps}',
        'max_size=${configuration.maxSize}',
      ]);
      await platform.registerSessionCleanup(
        adbPath: adbPath,
        serial: serial,
        forwardPort: port,
        serverProcessId: _serverProcess!.pid,
      );
      _pipeLogs(_serverProcess!.stdout);
      _pipeLogs(_serverProcess!.stderr);

      final reader = await _connect(port);
      final codecHeader = ByteData.sublistView(await reader.readExactly(12));
      final codecId = codecHeader.getUint32(0, Endian.big);
      if (codecId != _h264CodecId) {
        throw ScrcpyVideoException(
          ScrcpyVideoErrorCode.unsupportedScrcpyProtocol,
          'Expected H.264 codec id, received 0x${codecId.toRadixString(16)}',
        );
      }
      final width = codecHeader.getUint32(4, Endian.big);
      final height = codecHeader.getUint32(8, Endian.big);
      onSize(width, height);
      onLog('Direct H.264 socket connected: $width x $height');
      unawaited(_readFrames(reader));
    } catch (failure) {
      await stop();
      if (failure is ScrcpyVideoException) rethrow;
      if (failure is ProcessException) {
        throw ScrcpyVideoException(
          ScrcpyVideoErrorCode.adbCommandFailed,
          'Could not start the scrcpy server through adb: ${failure.message}',
          cause: failure,
        );
      }
      throw ScrcpyVideoException(
        ScrcpyVideoErrorCode.unsupportedScrcpyProtocol,
        'scrcpy${version == null ? '' : ' $version'} did not provide the '
        'expected H.264 stream protocol: $failure',
        cause: failure,
      );
    }
  }

  Future<_SocketByteReader> _connect(int port) async {
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    Object? lastError;
    while (_running && DateTime.now().isBefore(deadline)) {
      Socket? socket;
      try {
        socket = await Socket.connect(
          InternetAddress.loopbackIPv4,
          port,
          timeout: const Duration(milliseconds: 400),
        );
        socket.setOption(SocketOption.tcpNoDelay, true);
        final reader = _SocketByteReader(socket);
        await reader.readExactly(1).timeout(const Duration(milliseconds: 500));
        _socket = socket;
        return reader;
      } catch (error) {
        lastError = error;
        socket?.destroy();
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
    throw ScrcpyVideoException(
      ScrcpyVideoErrorCode.connectionFailed,
      'Timed out connecting to the scrcpy server: $lastError',
      cause: lastError,
    );
  }

  Future<void> _readFrames(_SocketByteReader reader) async {
    try {
      while (_running) {
        final header = ScrcpyVideoPacketHeader.parse(
          await reader.readExactly(12),
        );
        if (header.packetSize == 0 || header.packetSize > 16 * 1024 * 1024) {
          throw ScrcpyVideoException(
            ScrcpyVideoErrorCode.unsupportedScrcpyProtocol,
            'Invalid scrcpy packet size: ${header.packetSize}',
          );
        }
        final payload = await reader.readExactly(header.packetSize);
        try {
          await platform.decodeFrame(
            textureId: textureId,
            data: payload,
            presentationTimeUs: header.presentationTimeUs,
            isConfig: header.isConfig,
            isKeyFrame: header.isKeyFrame,
          );
        } catch (failure) {
          throw ScrcpyVideoException(
            ScrcpyVideoErrorCode.decoderFailed,
            'The native H.264 decoder rejected a frame: $failure',
            cause: failure,
          );
        }
      }
    } catch (failure) {
      if (!_running) return;
      if (failure is ScrcpyVideoException) {
        onError(failure);
      } else if (failure is SocketException) {
        onError(
          ScrcpyVideoException(
            ScrcpyVideoErrorCode.streamClosed,
            'The scrcpy video stream closed unexpectedly: ${failure.message}',
            cause: failure,
          ),
        );
      } else {
        onError(
          ScrcpyVideoException(
            ScrcpyVideoErrorCode.unsupportedScrcpyProtocol,
            'Could not parse the scrcpy video stream: $failure',
            cause: failure,
          ),
        );
      }
    }
  }

  Future<String> _scrcpyVersion() async {
    late final ProcessResult result;
    try {
      result = await Process.run(scrcpyPath, const ['--version']);
    } on ProcessException catch (failure) {
      throw ScrcpyVideoException(
        ScrcpyVideoErrorCode.scrcpyVersionUnavailable,
        'Could not run scrcpy --version: ${failure.message}',
        cause: failure,
      );
    }
    final match = RegExp(
      r'^scrcpy\s+(\S+)',
      multiLine: true,
    ).firstMatch('${result.stdout}');
    if (result.exitCode != 0 || match == null) {
      throw const ScrcpyVideoException(
        ScrcpyVideoErrorCode.scrcpyVersionUnavailable,
        'Could not determine the installed scrcpy version',
      );
    }
    return match.group(1)!;
  }

  String _findServerBinary() {
    final candidates = [
      configuration.serverPath,
      Platform.environment['SCRCPY_SERVER_PATH'],
      '/opt/homebrew/share/scrcpy/scrcpy-server',
      '/usr/local/share/scrcpy/scrcpy-server',
      '${File(scrcpyPath).parent.parent.path}/share/scrcpy/scrcpy-server',
    ];
    for (final candidate in candidates) {
      if (candidate != null && File(candidate).existsSync()) return candidate;
    }
    throw const ScrcpyVideoException(
      ScrcpyVideoErrorCode.scrcpyServerNotFound,
      'The scrcpy server binary was not found; set serverPath or '
      'SCRCPY_SERVER_PATH',
    );
  }

  Future<ProcessResult> _runAdb(
    List<String> arguments, {
    required String failureMessage,
  }) async {
    final result = await Process.run(adbPath, ['-s', serial, ...arguments]);
    if (result.exitCode != 0) {
      final detail = '${result.stderr}'.trim();
      throw ScrcpyVideoException(
        ScrcpyVideoErrorCode.adbCommandFailed,
        detail.isEmpty ? failureMessage : '$failureMessage: $detail',
      );
    }
    return result;
  }

  Future<void> _removeStaleForwards() async {
    final result = await Process.run(adbPath, const ['forward', '--list']);
    if (result.exitCode != 0) return;
    for (final line in const LineSplitter().convert('${result.stdout}')) {
      final columns = line.trim().split(RegExp(r'\s+'));
      if (columns.length == 3 &&
          columns[0] == serial &&
          columns[1].startsWith('tcp:') &&
          columns[2].startsWith('localabstract:scrcpy_5cf1')) {
        await Process.run(adbPath, [
          '-s',
          serial,
          'forward',
          '--remove',
          columns[1],
        ]);
      }
    }
  }

  void _pipeLogs(Stream<List<int>> output) {
    output.transform(utf8.decoder).transform(const LineSplitter()).listen((
      line,
    ) {
      if (_running && line.trim().isNotEmpty) onLog(line.trim());
    });
  }

  Future<void> stop() async {
    if (!_running && _serverProcess == null && _forwardPort == null) return;
    _running = false;
    _socket?.destroy();
    _socket = null;

    final process = _serverProcess;
    _serverProcess = null;
    if (process != null) {
      process.kill(ProcessSignal.sigint);
      try {
        await process.exitCode.timeout(const Duration(seconds: 2));
      } on TimeoutException {
        process.kill(ProcessSignal.sigterm);
      }
    }

    final port = _forwardPort;
    _forwardPort = null;
    if (port != null) {
      await Process.run(adbPath, [
        '-s',
        serial,
        'forward',
        '--remove',
        'tcp:$port',
      ]);
    }
    await Process.run(adbPath, [
      '-s',
      serial,
      'shell',
      'rm',
      _remoteServerPath,
    ]);
    await platform.clearSessionCleanup();
  }
}

class _SocketByteReader {
  _SocketByteReader(Socket socket) : _iterator = StreamIterator(socket);

  final StreamIterator<List<int>> _iterator;
  Uint8List _chunk = Uint8List(0);
  int _offset = 0;

  Future<Uint8List> readExactly(int length) async {
    final result = Uint8List(length);
    var written = 0;
    while (written < length) {
      if (_offset >= _chunk.length) {
        if (!await _iterator.moveNext()) {
          throw const SocketException('scrcpy video socket closed');
        }
        _chunk = Uint8List.fromList(_iterator.current);
        _offset = 0;
      }
      final count = min(length - written, _chunk.length - _offset);
      result.setRange(written, written + count, _chunk, _offset);
      written += count;
      _offset += count;
    }
    return result;
  }
}
