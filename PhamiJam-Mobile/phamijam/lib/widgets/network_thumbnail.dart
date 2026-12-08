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

    Widget network(String imageUrl, Widget onError) => CachedNetworkImage(
      imageUrl: imageUrl,
      width: width,
      height: height,
      fit: fit,
      placeholder: (context, _) => placeholder,
      errorWidget: (context, _, _) => onError,
      fadeInDuration: const Duration(milliseconds: 150),
    );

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
