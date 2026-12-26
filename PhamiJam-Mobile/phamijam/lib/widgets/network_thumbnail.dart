import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:phamijam/services/thumbnail_url.dart';

class NetworkThumbnail extends StatelessWidget {
  final String url;
  final double? width;
  final double? height;
  final BoxFit fit;
  final BorderRadius? borderRadius;
  final double iconSize;
  final int? hiResSize;

  const NetworkThumbnail({
    super.key,
    required this.url,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.borderRadius,
    this.iconSize = 20,
    this.hiResSize,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final placeholder = Container(
      width: width,
      height: height,
      color: colorScheme.surfaceContainerHigh,
      alignment: Alignment.center,
      child: Icon(
        Icons.music_note_rounded,
        size: iconSize,
        color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
      ),
    );

    Widget network(String imageUrl, Widget onError) {
      if (fit == BoxFit.cover && isLetterboxedYouTube(imageUrl)) {
        return _WithoutBars(
          width: width,
          height: height,
          builder: (imageWidth, imageHeight) => CachedNetworkImage(
            imageUrl: imageUrl,
            width: imageWidth,
            height: imageHeight,
            fit: imageWidth == null ? BoxFit.cover : BoxFit.fill,
            placeholder: (context, _) => placeholder,
            errorWidget: (context, _, _) => onError,
            fadeInDuration: const Duration(milliseconds: 150),
          ),
        );
      }
      return CachedNetworkImage(
        imageUrl: imageUrl,
        width: width,
        height: height,
        fit: fit,
        placeholder: (context, _) => placeholder,
        errorWidget: (context, _, _) => onError,
        fadeInDuration: const Duration(milliseconds: 150),
      );
    }

    final size = hiResSize;
    final sharpUrl = size == null ? url : hiResThumbnail(url, size: size);
    Widget image = url.isEmpty
        ? placeholder
        : sharpUrl == url
        ? network(url, placeholder)
        : network(sharpUrl, network(url, placeholder));

    if (borderRadius != null) {
      image = ClipRRect(borderRadius: borderRadius!, child: image);
    }
    return image;
  }
}

class _WithoutBars extends StatelessWidget {
  const _WithoutBars({
    required this.width,
    required this.height,
    required this.builder,
  });

  final double? width;
  final double? height;
  final Widget Function(double? imageWidth, double? imageHeight) builder;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final boxWidth = constraints.maxWidth;
          final boxHeight = constraints.maxHeight;
          if (!boxWidth.isFinite || !boxHeight.isFinite) {
            return builder(null, null);
          }
          final imageWidth = boxWidth > boxHeight * 16 / 9
              ? boxWidth
              : boxHeight * 16 / 9;
          final imageHeight = imageWidth * 3 / 4;
          return ClipRect(
            child: OverflowBox(
              minWidth: imageWidth,
              maxWidth: imageWidth,
              minHeight: imageHeight,
              maxHeight: imageHeight,
              child: builder(imageWidth, imageHeight),
            ),
          );
        },
      ),
    );
  }
}
