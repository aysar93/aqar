import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show appFlavor;
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'dart:typed_data';
import 'booking_media_service.dart';
import 'booking_storage_resolver.dart';
import '../widgets/media_image.dart' show resolveSingleAxisDecodeBounds;

/// Wait for authentication before resolving NetworkImage: its cache key does
/// not distinguish Authorization headers on the same URL.
class BookingMediaImage extends StatefulWidget {
  const BookingMediaImage(
      {super.key, required this.url, this.width, this.height, this.token});
  final String url;
  final double? width, height;
  final Future<String?>? token;

  static final Map<String, Uint8List> _v3MemoryCache = <String, Uint8List>{};
  static const int _maxV3CacheEntries = 32;

  static void clearCache() => _v3MemoryCache.clear();

  static bool isTrustedMediaUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return false;
    if (uri.scheme != 'https' && uri.scheme != 'http') return false;
    if (uri.scheme == 'http' &&
        uri.host != 'localhost' &&
        uri.host != '127.0.0.1') {
      return false;
    }
    final host = uri.host.toLowerCase();
    if (host == 'firebasestorage.googleapis.com' ||
        host == 'storage.googleapis.com' ||
        host.endsWith('.firebasestorage.app') ||
        RegExp(r'^us-central1-[a-z0-9_-]+\.cloudfunctions\.net$')
            .hasMatch(host)) {
      return true;
    }
    if (host == 'image.test' || host == '127.0.0.1' || host == 'localhost') {
      return true;
    }
    return false;
  }

  @override
  State<BookingMediaImage> createState() => _BookingMediaImageState();
}

class _BookingMediaImageState extends State<BookingMediaImage> {
  Future<Uint8List>? _v3Future;
  Future<String?>? _tokenFuture;

  bool get _isV3Path =>
      widget.url.startsWith('booking_media_v3/') ||
      widget.url.startsWith('booking_media/');

  @override
  void initState() {
    super.initState();
    _initFutures();
  }

  @override
  void didUpdateWidget(BookingMediaImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url || oldWidget.token != widget.token) {
      _initFutures();
    }
  }

  void _initFutures() {
    if (widget.url.startsWith('asset://')) {
      _v3Future = null;
      _tokenFuture = null;
      return;
    }
    if (_isV3Path) {
      _tokenFuture = null;
      _v3Future = _loadV3();
    } else {
      _v3Future = null;
      _tokenFuture = widget.token ??
          (Firebase.apps.isNotEmpty
              ? FirebaseAuth.instance.currentUser?.getIdToken()
              : null) ??
          Future<String?>.value(null);
    }
  }

  Future<Uint8List> _loadV3() async {
    final targetUrl = widget.url;
    final targetToken = widget.token;
    final uid = Firebase.apps.isNotEmpty
        ? (FirebaseAuth.instance.currentUser?.uid ?? '')
        : '';
    final cacheKey = '$uid::$targetUrl';
    final cached = BookingMediaImage._v3MemoryCache.remove(cacheKey);
    if (cached != null) {
      BookingMediaImage._v3MemoryCache[cacheKey] = cached;
      return cached;
    }
    final bearer = await (targetToken ??
        (Firebase.apps.isNotEmpty
            ? FirebaseAuth.instance.currentUser?.getIdToken()
            : null) ??
        Future<String?>.value(null));
    final bytes = await BookingMediaService.readImageData(
        BookingMediaService.videoUrl(
            BookingStorageResolver.currentBucket(), targetUrl),
        bearer);
    if (bytes.isNotEmpty && bytes.length <= 2 * 1024 * 1024) {
      if (BookingMediaImage._v3MemoryCache.length >=
          BookingMediaImage._maxV3CacheEntries) {
        BookingMediaImage._v3MemoryCache
            .remove(BookingMediaImage._v3MemoryCache.keys.first);
      }
      BookingMediaImage._v3MemoryCache[cacheKey] = bytes;
    }
    return bytes;
  }

  Widget placeholder(BuildContext context, {bool loading = false}) => SizedBox(
      width: widget.width,
      height: widget.height,
      child: ColoredBox(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          child: Center(
              child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: loading
                      ? const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : Column(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.broken_image_outlined,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant),
                          const SizedBox(height: 8),
                          Text('تعذر تحميل الصورة',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant))
                        ])))));

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
    final memoryBounds = resolveSingleAxisDecodeBounds(
      width: widget.width,
      height: widget.height,
      devicePixelRatio: dpr,
      maxPx: 1400,
      fallbackLogicalWidth: 500,
    );
    final networkBounds = resolveSingleAxisDecodeBounds(
      width: widget.width,
      height: widget.height,
      devicePixelRatio: dpr,
      maxPx: 1400,
      fallbackLogicalWidth: null,
    );

    if (widget.url.startsWith('asset://')) {
      if (!kDebugMode ||
          appFlavor != 'bookingsOfflinePreview' ||
          !const bool.fromEnvironment('BOOKING_OFFLINE_PREVIEW'))
        return placeholder(context);
      return Image.asset(widget.url.substring(8),
          width: widget.width,
          height: widget.height,
          cacheWidth: memoryBounds.width,
          cacheHeight: memoryBounds.height,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => placeholder(context));
    }
    if (_isV3Path) {
      return FutureBuilder<Uint8List>(
          future: _v3Future,
          builder: (context, snapshot) {
            if (snapshot.hasError) return placeholder(context);
            if (!snapshot.hasData) return placeholder(context, loading: true);
            return Image.memory(snapshot.data!,
                width: widget.width,
                height: widget.height,
                cacheWidth: memoryBounds.width,
                cacheHeight: memoryBounds.height,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => placeholder(context));
          });
    }
    return FutureBuilder<String?>(
        future: _tokenFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return SizedBox(
                width: widget.width,
                height: widget.height,
                child: const Center(child: CircularProgressIndicator()));
          }
          if (snapshot.hasError) return placeholder(context);
          final canAttach =
              snapshot.data != null && BookingMediaImage.isTrustedMediaUrl(widget.url);
          return Image.network(widget.url,
              width: widget.width,
              height: widget.height,
              cacheWidth: networkBounds.width,
              cacheHeight: networkBounds.height,
              fit: BoxFit.cover,
              headers: canAttach
                  ? {'Authorization': 'Bearer ${snapshot.data}'}
                  : null,
              loadingBuilder: (_, child, progress) => progress == null
                  ? child
                  : placeholder(context, loading: true),
              errorBuilder: (_, __, ___) => placeholder(context));
        });
  }
}
