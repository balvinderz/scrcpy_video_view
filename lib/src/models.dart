import 'dart:convert';

/// Lifecycle states reported by the video controller.
enum ScrcpyVideoState {
  /// No stream or transition is active.
  idle,

  /// Native resources and the scrcpy server are being started.
  starting,

  /// Video metadata has arrived and frames are being decoded.
  streaming,

  /// Stream resources are being released.
  stopping,

  /// The stream ended because an error occurred.
  error,
}

/// An adb-authorized Android device available for streaming.
class ScrcpyDevice {
  /// Creates a device description from its adb [serial] and optional [model].
  const ScrcpyDevice({required this.serial, this.model});

  /// Stable device identifier reported by adb.
  final String serial;

  /// Device model reported by adb, when available.
  final String? model;

  /// Human-readable model name suitable for selection UI.
  String get displayName => model?.replaceAll('_', ' ') ?? 'Android device';

  /// Parses the output of `adb devices -l` and returns authorized devices.
  static List<ScrcpyDevice> parseAdbOutput(String output) {
    final devices = <ScrcpyDevice>[];
    for (final rawLine in const LineSplitter().convert(output)) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('List of devices')) continue;
      final columns = line.split(RegExp(r'\s+'));
      if (columns.length < 2 || columns[1] != 'device') continue;

      String? model;
      for (final column in columns.skip(2)) {
        if (column.startsWith('model:')) {
          model = column.substring('model:'.length);
          break;
        }
      }
      devices.add(ScrcpyDevice(serial: columns.first, model: model));
    }
    return devices;
  }
}

/// Executable paths and video encoder settings for a scrcpy stream.
class ScrcpyVideoConfiguration {
  /// Creates stream configuration with low-latency defaults.
  const ScrcpyVideoConfiguration({
    this.adbPath,
    this.scrcpyPath,
    this.serverPath,
    this.maxSize = 1920,
    this.maxFps = 60,
    this.videoBitRate = 8000000,
  })  : assert(maxSize > 0),
        assert(maxFps > 0),
        assert(videoBitRate > 0);

  /// Explicit adb executable path, or `null` to discover it automatically.
  final String? adbPath;

  /// Explicit scrcpy executable path, or `null` to discover it automatically.
  final String? scrcpyPath;

  /// Explicit scrcpy server path, or `null` to use environment and standard
  /// installation locations.
  final String? serverPath;

  /// Maximum encoded width or height in pixels.
  final int maxSize;

  /// Maximum requested video frame rate.
  final int maxFps;

  /// Requested H.264 bitrate in bits per second.
  final int videoBitRate;
}

/// Machine-readable categories for scrcpy video failures.
enum ScrcpyVideoErrorCode {
  /// The current operating system is not supported.
  unsupportedPlatform,

  /// The adb executable could not be found.
  adbNotFound,

  /// The scrcpy executable could not be found.
  scrcpyNotFound,

  /// adb reported no connected and authorized devices.
  noAuthorizedDevices,

  /// An adb command could not be started or returned a non-zero exit code.
  adbCommandFailed,

  /// The installed scrcpy version could not be determined.
  scrcpyVersionUnavailable,

  /// The scrcpy server binary could not be found.
  scrcpyServerNotFound,

  /// The client could not connect to the forwarded scrcpy socket.
  connectionFailed,

  /// The installed scrcpy server used an incompatible wire protocol.
  unsupportedScrcpyProtocol,

  /// The native video decoder rejected an encoded frame.
  decoderFailed,

  /// An active scrcpy video stream closed unexpectedly.
  streamClosed,

  /// An unexpected failure occurred outside the known error categories.
  unexpected,
}

/// Error raised while discovering devices or managing a scrcpy stream.
class ScrcpyVideoException implements Exception {
  /// Creates a typed exception with a user-readable [message].
  const ScrcpyVideoException(this.code, this.message, {this.cause});

  /// Machine-readable category suitable for targeted application UI.
  final ScrcpyVideoErrorCode code;

  /// Description of the failure.
  final String message;

  /// Original platform or process failure, when available.
  final Object? cause;

  @override
  String toString() => message;
}
