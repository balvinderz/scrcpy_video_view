import 'dart:typed_data';

import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import 'scrcpy_video_view_method_channel.dart';

/// Interface implemented by platform-specific scrcpy video backends.
abstract class ScrcpyVideoPlatform extends PlatformInterface {
  /// Creates a platform interface guarded by the plugin verification token.
  ScrcpyVideoPlatform() : super(token: _token);

  static final Object _token = Object();
  static ScrcpyVideoPlatform _instance = MethodChannelScrcpyVideoView();

  /// Active platform implementation.
  static ScrcpyVideoPlatform get instance => _instance;

  /// Replaces the active platform implementation after token verification.
  static set instance(ScrcpyVideoPlatform instance) {
    PlatformInterface.verifyToken(instance, _token);
    _instance = instance;
  }

  /// Registers a native texture and returns its Flutter texture identifier.
  Future<int> createTexture() {
    throw UnimplementedError('createTexture() has not been implemented.');
  }

  /// Sends one encoded H.264 access unit to the native decoder.
  Future<void> decodeFrame({
    required int textureId,
    required Uint8List data,
    required int presentationTimeUs,
    required bool isConfig,
    required bool isKeyFrame,
  }) {
    throw UnimplementedError('decodeFrame() has not been implemented.');
  }

  /// Releases the native texture identified by [textureId].
  Future<void> disposeTexture(int textureId) {
    throw UnimplementedError('disposeTexture() has not been implemented.');
  }

  /// Registers enough native state to clean up an active adb tunnel if the
  /// macOS host terminates before Dart cleanup runs.
  Future<void> registerSessionCleanup({
    required String adbPath,
    required String serial,
    required int forwardPort,
    int? serverProcessId,
  }) {
    throw UnimplementedError(
      'registerSessionCleanup() has not been implemented.',
    );
  }

  /// Clears native emergency-cleanup state after normal stream shutdown.
  Future<void> clearSessionCleanup() {
    throw UnimplementedError('clearSessionCleanup() has not been implemented.');
  }
}
