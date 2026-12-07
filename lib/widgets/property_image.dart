import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'media_image.dart' show resolveSingleAxisDecodeBounds;

class PropertyImage extends StatelessWidget {
  final String imagePath;
  final double? width;
  final double? height;
  final BorderRadius? borderRadius;

  const PropertyImage({
    super.key,
    required this.imagePath,
    this.width,
    this.height,
    this.borderRadius,
  });

  bool get _isAsset => imagePath.startsWith('assets/');

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
    final decodeBounds = resolveSingleAxisDecodeBounds(
      width: width,
      height: height,
      devicePixelRatio: dpr,
      maxPx: 1400,
      fallbackLogicalWidth: 500,
    );
    final Widget image;

    if (_isAsset) {
      image = _buildAssetImage(isDark, decodeBounds.width, decodeBounds.height);
    } else {
      image = _buildCachedNetworkImageProvider(
          isDark, decodeBounds.width, decodeBounds.height);
    }

    if (borderRadius == null) {
      return image;
    }

    return ClipRRect(
      borderRadius: borderRadius!,
      child: image,
    );
  }

  Widget _buildAssetImage(bool isDark, int? cacheWidth, int? cacheHeight) {
    return Container(
      width: width,
      height: height,
      color: isDark ? const Color(0xff0F172A) : const Color(0xFFF1F5F9),
      alignment: Alignment.center,
      child: Image.asset(
        imagePath,
        width: width,
        height: height,
        cacheWidth: cacheWidth,
        cacheHeight: cacheHeight,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => _errorWidget(isDark),
      ),
    );
  }

  Widget _buildCachedNetworkImageProvider(
      bool isDark, int? memWidth, int? memHeight) {
    return CachedNetworkImage(
      imageUrl: imagePath,
      width: width,
      height: height,
      memCacheWidth: memWidth,
      memCacheHeight: memHeight,
      fit: BoxFit.cover,
      placeholder: (_, __) => Container(
        width: width,
        height: height,
        color: const Color.fromARGB(255, 168, 180, 202),
        alignment: Alignment.center,
        child: const CircularProgressIndicator(
          color: Color(0xffC5A16B),
        ),
      ),
      errorWidget: (_, __, ___) => _errorWidget(isDark),
    );
  }

  Widget _errorWidget(bool isDark) {
    return Container(
      width: width,
      height: height,
      color: isDark ? const Color(0xff1E293B) : const Color(0xFFF1F5F9),
      alignment: Alignment.center,
      child: const Icon(
        Icons.home_work_rounded,
        color: Color(0xffC5A16B),
        size: 70,
      ),
    );
  }
}
