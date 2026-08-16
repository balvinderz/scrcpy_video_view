import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:scrcpy_video_view/scrcpy_video_view.dart';
import 'package:scrcpy_video_view/src/direct_scrcpy_client.dart';

void main() {
  group('ScrcpyDevice.parseAdbOutput', () {
    test('returns only authorized devices', () {
      const output = '''
List of devices attached
serial-one device model:Pixel_Fold transport_id:1
serial-two unauthorized transport_id:2
''';

      final devices = ScrcpyDevice.parseAdbOutput(output);

      expect(devices, hasLength(1));
      expect(devices.single.serial, 'serial-one');
      expect(devices.single.displayName, 'Pixel Fold');
    });
  });

  test('ScrcpyVideoException exposes a machine-readable error code', () {
    const cause = 'process failed';
    const exception = ScrcpyVideoException(
      ScrcpyVideoErrorCode.adbCommandFailed,
      'Could not query adb devices',
      cause: cause,
    );

    expect(exception.code, ScrcpyVideoErrorCode.adbCommandFailed);
    expect(exception.message, 'Could not query adb devices');
    expect(exception.cause, cause);
    expect(exception.toString(), exception.message);
  });

  group('ScrcpyVideoController setup errors', () {
    test('reports adbNotFound for an invalid explicit adb path', () async {
      final controller = ScrcpyVideoController(
        configuration: const ScrcpyVideoConfiguration(
          adbPath: '/definitely/missing/scrcpy-video-view-adb',
        ),
      );
      addTearDown(controller.dispose);

      await expectLater(
        controller.discoverDevices(),
        throwsA(
          isA<ScrcpyVideoException>().having(
            (error) => error.code,
            'code',
            ScrcpyVideoErrorCode.adbNotFound,
          ),
        ),
      );
    });

    test('reports noAuthorizedDevices for an empty adb result', () async {
      final directory = await Directory.systemTemp.createTemp(
        'scrcpy_video_view_test_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final fakeAdb = File('${directory.path}/adb');
      await fakeAdb.writeAsString(
        '#!/bin/sh\nprintf "List of devices attached\\n\\n"\n',
      );
      final chmod = await Process.run('/bin/chmod', ['+x', fakeAdb.path]);
      expect(chmod.exitCode, 0);

      final controller = ScrcpyVideoController(
        configuration: ScrcpyVideoConfiguration(adbPath: fakeAdb.path),
      );
      addTearDown(controller.dispose);

      await expectLater(
        controller.discoverDevices(),
        throwsA(
          isA<ScrcpyVideoException>().having(
            (error) => error.code,
            'code',
            ScrcpyVideoErrorCode.noAuthorizedDevices,
          ),
        ),
      );
    });

    test(
      'reports scrcpyNotFound before creating native resources',
      () async {
        final controller = ScrcpyVideoController(
          configuration: const ScrcpyVideoConfiguration(
            adbPath: '/usr/bin/true',
            scrcpyPath: '/definitely/missing/scrcpy-video-view',
          ),
        );
        addTearDown(controller.dispose);

        await expectLater(
          controller.start('test-device'),
          throwsA(
            isA<ScrcpyVideoException>().having(
              (error) => error.code,
              'code',
              ScrcpyVideoErrorCode.scrcpyNotFound,
            ),
          ),
        );
        expect(controller.error?.code, ScrcpyVideoErrorCode.scrcpyNotFound);
      },
      skip: !Platform.isMacOS,
    );
  });

  group('ScrcpyVideoPacketHeader', () {
    test('parses configuration packets', () {
      final header = ScrcpyVideoPacketHeader.parse(
        Uint8List.fromList([0x80, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 5]),
      );

      expect(header.isConfig, isTrue);
      expect(header.isKeyFrame, isFalse);
      expect(header.presentationTimeUs, 0);
      expect(header.packetSize, 5);
    });

    test('parses key frames', () {
      final header = ScrcpyVideoPacketHeader.parse(
        Uint8List.fromList([0x40, 0, 0, 0, 0, 0, 0, 42, 0, 0, 4, 0]),
      );

      expect(header.isConfig, isFalse);
      expect(header.isKeyFrame, isTrue);
      expect(header.presentationTimeUs, 42);
      expect(header.packetSize, 1024);
    });
  });
}
