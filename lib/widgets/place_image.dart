import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:trip_viewer/models/trip_plan.dart';

String getImageUrlById(String id) {
  return 'https://itin-dev.sfo2.cdn.digitaloceanspaces.com/freeImage/$id';
}

String? getImageUrl(Block block, PlaceMetadata? metadata) {
  if (block.imageKeys.isNotEmpty) {
    return getImageUrlById(block.imageKeys.first);
  } else if (metadata != null && metadata.imageKeys.isNotEmpty) {
    return getImageUrlById(metadata.imageKeys.first);
  } else {
    return null;
  }
}

class PlaceImage extends StatelessWidget {
  final Block block;
  final PlaceMetadata? metadata;

  const PlaceImage({
    super.key,
    required this.block,
    required this.metadata,
  });

  @override
  Widget build(BuildContext context) {
    final imageUrl = getImageUrl(block, metadata);
    if (imageUrl == null) return const SizedBox.shrink();
    return CoverImage(url: imageUrl);
  }
}

/// A decorative network image that covers its (bounded) box and is decoded at
/// roughly the size it is displayed at. Shows [icon] while there's no image.
class CoverImage extends StatelessWidget {
  final String? url;
  final IconData icon;

  const CoverImage({super.key, required this.url, this.icon = Icons.place});

  /// Only the decode width is set, so the aspect ratio is preserved. The width
  /// also accounts for landscape (up to 16:9) images filling a tall box, and
  /// is rounded up so that resizing a window doesn't decode at every pixel.
  static int decodeWidth(Size box, double devicePixelRatio) {
    const step = 128;
    final width = math.max(box.width, box.height * 16 / 9) * devicePixelRatio;
    return math.max(1, (width / step).ceil()) * step;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final placeholder = ColoredBox(
      color: colorScheme.primaryContainer,
      child: Center(
        child: Icon(icon, size: 28, color: colorScheme.onPrimaryContainer),
      ),
    );
    final imageUrl = url;
    if (imageUrl == null) return placeholder;

    final devicePixelRatio = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(
      builder: (context, constraints) => Image(
        image: ResizeImage(
          CachedNetworkImageProvider(imageUrl),
          width: decodeWidth(constraints.biggest, devicePixelRatio),
        ),
        width: constraints.maxWidth,
        height: constraints.maxHeight,
        fit: BoxFit.cover,
        excludeFromSemantics: true,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => placeholder,
        frameBuilder: (_, child, frame, wasSynchronouslyLoaded) {
          if (wasSynchronouslyLoaded) return child;
          return Stack(
            fit: StackFit.expand,
            children: [
              placeholder,
              AnimatedOpacity(
                opacity: frame == null ? 0 : 1,
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOut,
                child: child,
              ),
            ],
          );
        },
      ),
    );
  }
}
