import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scrcpy_video_view/scrcpy_video_view_method_channel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final platform = MethodChannelScrcpyVideoView();
  const channel = MethodChannel('scrcpy_video_view');
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return call.method == 'createTexture' ? 17 : null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('forwards texture and session-cleanup operations', () async {
    final id = await platform.createTexture();
    await platform.decodeFrame(
      textureId: id,
      data: Uint8List.fromList([0, 0, 0, 1, 0x65]),
      presentationTimeUs: 42,
      isConfig: false,
      isKeyFrame: true,
    );
    await platform.registerSessionCleanup(
      adbPath: '/opt/homebrew/bin/adb',
      serial: 'device-1',
      forwardPort: 27183,
      serverProcessId: 1234,
    );
    await platform.clearSessionCleanup();
    await platform.disposeTexture(id);

    expect(id, 17);
    expect(calls.map((call) => call.method), [
      'createTexture',
      'decodeFrame',
      'registerSessionCleanup',
      'clearSessionCleanup',
      'disposeTexture',
    ]);
    expect(calls[2].arguments, {
      'adbPath': '/opt/homebrew/bin/adb',
      'serial': 'device-1',
      'forwardPort': 27183,
      'serverProcessId': 1234,
    });
  });
}
