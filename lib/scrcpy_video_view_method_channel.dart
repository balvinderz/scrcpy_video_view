import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'scrcpy_video_view_platform_interface.dart';

/// Method-channel implementation of [ScrcpyVideoPlatform].
class MethodChannelScrcpyVideoView extends ScrcpyVideoPlatform {
  @visibleForTesting
  final methodChannel = const MethodChannel('scrcpy_video_view');

  @override
  Future<int> createTexture() async {
    final id = await methodChannel.invokeMethod<int>('createTexture');
    if (id == null) throw StateError('Native texture creation returned null');
    return id;
  }

  @override
  Future<void> decodeFrame({
    required int textureId,
    required Uint8List data,
    required int presentationTimeUs,
    required bool isConfig,
    required bool isKeyFrame,
  }) {
    return methodChannel.invokeMethod<void>('decodeFrame', {
      'textureId': textureId,
      'data': data,
      'pts': presentationTimeUs,
      'config': isConfig,
      'keyFrame': isKeyFrame,
    });
  }

  @override
  Future<void> disposeTexture(int textureId) {
    return methodChannel.invokeMethod<void>('disposeTexture', {
      'textureId': textureId,
    });
  }

  @override
  Future<void> registerSessionCleanup({
    required String adbPath,
    required String serial,
    required int forwardPort,
    int? serverProcessId,
  }) {
    return methodChannel.invokeMethod<void>('registerSessionCleanup', {
      'adbPath': adbPath,
      'serial': serial,
      'forwardPort': forwardPort,
      'serverProcessId': serverProcessId,
    });
  }

  @override
  Future<void> clearSessionCleanup() {
    return methodChannel.invokeMethod<void>('clearSessionCleanup');
  }
}
