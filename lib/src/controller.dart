import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../scrcpy_video_view_platform_interface.dart';
import 'direct_scrcpy_client.dart';
import 'models.dart';

/// Controls device discovery and the lifecycle of a scrcpy video stream.
///
/// Create one controller per active video view and dispose it with the owning
/// widget. State changes are reported through [ChangeNotifier].
class ScrcpyVideoController extends ChangeNotifier {
  /// Creates a controller with optional executable and encoder configuration.
  ScrcpyVideoController({
    this.configuration = const ScrcpyVideoConfiguration(),
    ScrcpyVideoPlatform? platform,
  }) : _platform = platform ?? ScrcpyVideoPlatform.instance;

  /// Executable paths and encoding settings used for new streams.
  final ScrcpyVideoConfiguration configuration;
  final ScrcpyVideoPlatform _platform;

  ScrcpyVideoState _state = ScrcpyVideoState.idle;
  int? _textureId;
  int? _videoWidth;
  int? _videoHeight;
  ScrcpyVideoException? _error;

  final List<String> _logs = [];
  DirectScrcpyClient? _client;
  int _generation = 0;
  bool _disposed = false;

  /// Current stream lifecycle state.
  ScrcpyVideoState get state => _state;

  /// Flutter texture identifier, available after native texture creation.
  int? get textureId => _textureId;

  /// Encoded video width reported by the scrcpy server.
  int? get videoWidth => _videoWidth;

  /// Encoded video height reported by the scrcpy server.
  int? get videoHeight => _videoHeight;

  /// Most recent stream failure, or `null` when no failure is active.
  ScrcpyVideoException? get error => _error;

  /// Diagnostic messages from adb, scrcpy, and the stream client.
  UnmodifiableListView<String> get logs => UnmodifiableListView(_logs);

  /// Whether video metadata has been received and streaming has started.
  bool get isStreaming => _state == ScrcpyVideoState.streaming;

  /// Current video aspect ratio, or `null` before metadata arrives.
  double? get aspectRatio => _videoWidth != null && _videoHeight != null
      ? _videoWidth! / _videoHeight!
      : null;

  /// Returns adb-authorized Android devices visible to this host.
  Future<List<ScrcpyDevice>> discoverDevices() async {
    final adb = _resolveExecutable(
      'adb',
      configuration.adbPath,
      ScrcpyVideoErrorCode.adbNotFound,
    );
    late final ProcessResult result;
    try {
      result = await Process.run(adb, const ['devices', '-l']);
    } on ProcessException catch (failure) {
      throw ScrcpyVideoException(
        ScrcpyVideoErrorCode.adbCommandFailed,
        'Could not run adb devices: ${failure.message}',
        cause: failure,
      );
    }
    if (result.exitCode != 0) {
      final detail = '${result.stderr}'.trim();
      throw ScrcpyVideoException(
        ScrcpyVideoErrorCode.adbCommandFailed,
        detail.isEmpty ? 'adb devices failed' : 'adb devices failed: $detail',
      );
    }
    final devices = ScrcpyDevice.parseAdbOutput('${result.stdout}');
    if (devices.isEmpty) {
      throw const ScrcpyVideoException(
        ScrcpyVideoErrorCode.noAuthorizedDevices,
        'No authorized Android device was found. Connect a device, enable USB '
        'debugging, and accept the authorization prompt.',
      );
    }
    return devices;
  }

  /// Starts streaming the Android device identified by [serial].
  ///
  /// Throws [ScrcpyVideoException] when setup or streaming initialization
  /// fails. Calling this while another lifecycle transition is active is a
  /// no-op.
  Future<void> start(String serial) async {
    if (_disposed) throw StateError('The controller has been disposed');
    if (_state == ScrcpyVideoState.starting ||
        _state == ScrcpyVideoState.streaming ||
        _state == ScrcpyVideoState.stopping) {
      return;
    }
    if (!Platform.isMacOS) {
      throw const ScrcpyVideoException(
        ScrcpyVideoErrorCode.unsupportedPlatform,
        'scrcpy_video_view currently supports macOS only',
      );
    }

    final generation = ++_generation;
    _state = ScrcpyVideoState.starting;
    _error = null;
    _videoWidth = null;
    _videoHeight = null;
    _logs.clear();
    _notify();

    try {
      final adb = _resolveExecutable(
        'adb',
        configuration.adbPath,
        ScrcpyVideoErrorCode.adbNotFound,
      );
      final scrcpy = _resolveExecutable(
        'scrcpy',
        configuration.scrcpyPath,
        ScrcpyVideoErrorCode.scrcpyNotFound,
      );
      final id = await _platform.createTexture();
      _textureId = id;
      _notify();

      final client = DirectScrcpyClient(
        adbPath: adb,
        scrcpyPath: scrcpy,
        serial: serial,
        textureId: id,
        configuration: configuration,
        platform: _platform,
        onLog: (line) {
          if (generation != _generation) return;
          _appendLog(line);
          _notify();
        },
        onSize: (width, height) {
          if (generation != _generation) return;
          _videoWidth = width;
          _videoHeight = height;
          _state = ScrcpyVideoState.streaming;
          _notify();
        },
        onError: (failure) {
          if (generation == _generation) {
            unawaited(_handleFailure(failure, generation));
          }
        },
      );
      _client = client;
      await client.start();
    } catch (failure) {
      if (generation != _generation) return;
      await _release();
      final exception = _normalizeFailure(failure);
      _state = ScrcpyVideoState.error;
      _error = exception;
      _appendLog('ERROR [${exception.code.name}]: ${exception.message}');
      _notify();
      throw exception;
    }
  }

  /// Stops the active stream and releases its texture and adb resources.
  Future<void> stop() async {
    if (_state == ScrcpyVideoState.idle ||
        _state == ScrcpyVideoState.stopping) {
      return;
    }
    ++_generation;
    _state = ScrcpyVideoState.stopping;
    _notify();
    await _release();
    _state = ScrcpyVideoState.idle;
    _videoWidth = null;
    _videoHeight = null;
    _error = null;
    _appendLog('Stream stopped');
    _notify();
  }

  Future<void> _handleFailure(Object failure, int generation) async {
    if (_disposed || generation != _generation) return;
    await _release();
    final exception = _normalizeFailure(failure);
    _state = ScrcpyVideoState.error;
    _error = exception;
    _appendLog('ERROR [${exception.code.name}]: ${exception.message}');
    _notify();
  }

  Future<void> _release() async {
    final client = _client;
    _client = null;
    await client?.stop();
    final id = _textureId;
    _textureId = null;
    if (id != null) await _platform.disposeTexture(id);
  }

  void _appendLog(String line) {
    debugPrint('[scrcpy_video_view] $line');
    _logs.add(line);
    if (_logs.length > 100) _logs.removeAt(0);
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  static String _resolveExecutable(
    String name,
    String? explicitPath,
    ScrcpyVideoErrorCode notFoundCode,
  ) {
    if (explicitPath != null) {
      if (File(explicitPath).existsSync()) return explicitPath;
      throw ScrcpyVideoException(
        notFoundCode,
        '$name was not found at the configured path: $explicitPath',
      );
    }
    final candidates = <String>[
      ...?Platform.environment['PATH']
          ?.split(':')
          .map((directory) => '$directory/$name'),
      '/opt/homebrew/bin/$name',
      '/usr/local/bin/$name',
    ];
    for (final candidate in candidates) {
      if (File(candidate).existsSync()) return candidate;
    }
    throw ScrcpyVideoException(
      notFoundCode,
      '$name was not found; provide an explicit ${name}Path',
    );
  }

  static ScrcpyVideoException _normalizeFailure(Object failure) {
    if (failure is ScrcpyVideoException) return failure;
    return ScrcpyVideoException(
      ScrcpyVideoErrorCode.unexpected,
      'Unexpected scrcpy video failure: $failure',
      cause: failure,
    );
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    ++_generation;
    unawaited(_release());
    super.dispose();
  }
}
