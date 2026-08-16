import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:scrcpy_video_view/scrcpy_video_view_platform_interface.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('creates and disposes a native texture', (tester) async {
    final textureId = await ScrcpyVideoPlatform.instance.createTexture();
    expect(textureId, isNonNegative);
    await ScrcpyVideoPlatform.instance.disposeTexture(textureId);
  });
}
