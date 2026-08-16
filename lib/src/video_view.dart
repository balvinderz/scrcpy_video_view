import 'package:flutter/widgets.dart';

import 'controller.dart';

/// Renders frames produced by a [ScrcpyVideoController] as a Flutter texture.
class ScrcpyVideo extends StatelessWidget {
  /// Creates a video surface bound to [controller].
  const ScrcpyVideo({
    super.key,
    required this.controller,
    this.fit = BoxFit.contain,
    this.backgroundColor = const Color(0xFF000000),
    this.placeholder,
    this.filterQuality = FilterQuality.low,
  });

  /// Controller that owns the stream and native texture.
  final ScrcpyVideoController controller;

  /// How the video is inscribed into the available layout space.
  final BoxFit fit;

  /// Color painted behind the video or placeholder.
  final Color backgroundColor;

  /// Widget displayed until stream dimensions and a texture are available.
  final Widget? placeholder;

  /// Sampling quality used by Flutter when scaling the texture.
  final FilterQuality filterQuality;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final textureId = controller.textureId;
        final width = controller.videoWidth;
        final height = controller.videoHeight;
        if (textureId == null || width == null || height == null) {
          return ColoredBox(
            color: backgroundColor,
            child: placeholder ?? const SizedBox.expand(),
          );
        }

        return ColoredBox(
          color: backgroundColor,
          child: FittedBox(
            fit: fit,
            child: SizedBox(
              width: width.toDouble(),
              height: height.toDouble(),
              child: Texture(
                textureId: textureId,
                filterQuality: filterQuality,
              ),
            ),
          ),
        );
      },
    );
  }
}
