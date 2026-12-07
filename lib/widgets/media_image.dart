import 'dart:async';
import 'dart:io';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../services/media_store.dart';
import '../services/media_location.dart';

/// Computes single-axis decode bounds (`cacheWidth` OR `cacheHeight`, never both)
/// so Flutter's `ResizeImage` preserves the original photo aspect ratio without
/// stretching or squashing landscape, portrait, or square images.
({int? width, int? height}) resolveSingleAxisDecodeBounds({
  double? width,
  double? height,
  required double devicePixelRatio,
  int minPx = 64,
  int maxPx = 1400,
  double? fallbackLogicalWidth = 600,
}) {
  final dpr = devicePixelRatio.isFinite && devicePixelRatio > 0
      ? devicePixelRatio
      : 2.0;
  int? scale(double? logical) {
    if (logical == null || !logical.isFinite || logical <= 0) return null;
    return (logical * dpr).round().clamp(minPx, maxPx);
  }

  final w = scale(width);
  final h = scale(height);
  if (w != null && h != null) {
    return w >= h ? (width: w, height: null) : (width: null, height: h);
  }
  if (w != null || h != null) {
    return (width: w, height: h);
  }
  final fallback = scale(fallbackLogicalWidth);
  return (width: fallback, height: null);
}

// Private images use authenticated SDK reads, never a persistent network-image cache.
// Legacy Cloudinary and public HTTPS links continue using the existing network path.
class MediaImage extends StatefulWidget {
  final String url;
  final MediaStore? store;
  final double? width, height;
  final BoxFit? fit;
  final ImageErrorWidgetBuilder? errorBuilder;
  final ImageLoadingBuilder? loadingBuilder;
  final FilterQuality filterQuality;
  final BaseCacheManager? publicCacheManager;
  final Animation<double>? opacity;
  const MediaImage(this.url,
      {super.key,
      this.store,
      this.width,
      this.height,
      this.fit,
      this.errorBuilder,
      this.loadingBuilder,
      this.filterQuality = FilterQuality.medium,
      this.publicCacheManager,
      this.opacity});
  @override
  State<MediaImage> createState() => _MediaImageState();
}

class _MediaImageState extends State<MediaImage> with WidgetsBindingObserver {
  Timer? _retry;
  int _attempt = 0;
  int _epoch = 0;
  bool _hasError = false;
  bool _observingLifecycle = false;

  void _ensureLifecycleObserver() {
    if (_observingLifecycle) return;
    _observingLifecycle = true;
    WidgetsBinding.instance.addObserver(this);
  }

  void _removeLifecycleObserver() {
    if (!_observingLifecycle) return;
    _observingLifecycle = false;
    WidgetsBinding.instance.removeObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted && _hasError) {
      _retry?.cancel();
      _hasError = false;
      _removeLifecycleObserver();
      setState(() {
        _epoch++;
        _load();
      });
    }
  }

  @override
  void dispose() {
    _retry?.cancel();
    _removeLifecycleObserver();
    super.dispose();
  }

  void _scheduleRetry(Object error) {
    final status = error is HttpExceptionWithStatus
        ? error.statusCode
        : error is NetworkImageLoadException
            ? error.statusCode
            : null;
    if (status != null && status != 408 && status != 429 && status < 500) {
      return;
    }
    if (status == null &&
        error is! SocketException &&
        error is! TimeoutException) {
      return;
    }
    _hasError = true;
    _ensureLifecycleObserver();
    if (_retry?.isActive ?? false) {
      return;
    }
    const seconds = [5, 10, 20, 40, 60];
    _retry = Timer(Duration(seconds: seconds[_attempt < 4 ? _attempt : 4]), () {
      if (mounted) {
        _hasError = false;
        _removeLifecycleObserver();
        setState(() {
          _attempt++;
        });
      }
    });
  }

  MediaStore get _store => widget.store ?? MediaStore.instance;
  String get _bucket => widget.store?.bucket ?? MediaLocation.defaultBucket;
  Future<Uint8List>? _bytes;
  String? _loadedUid;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(MediaImage old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url || old.store != widget.store) {
      _retry?.cancel();
      _attempt = 0;
      _hasError = false;
      _removeLifecycleObserver();
      _load();
    }
  }

  bool get _privateImage => MediaLocation.needsAuth(widget.url, _bucket);
  void _load() {
    _loadedUid = _privateImage ? _store.auth.currentUser?.uid : null;
    _bytes = _loadedUid == null ? null : _store.readPrivate(widget.url);
  }

  Widget _error(Object error) =>
      widget.errorBuilder?.call(context, error, null) ??
      const Icon(Icons.broken_image);
  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
    final decodeBounds = resolveSingleAxisDecodeBounds(
      width: widget.width,
      height: widget.height,
      devicePixelRatio: dpr,
      maxPx: 1600,
      fallbackLogicalWidth: 600,
    );

    if (!_privateImage) {
      return CachedNetworkImage(
          key: ValueKey('${widget.url}:$_attempt:$_epoch'),
          imageUrl: widget.url,
          cacheManager: widget.publicCacheManager,
          width: widget.width,
          height: widget.height,
          memCacheWidth: decodeBounds.width,
          memCacheHeight: decodeBounds.height,
          fit: widget.fit,
          filterQuality: widget.filterQuality,
          imageBuilder: widget.opacity == null
              ? null
              : (context, provider) => Image(
                  image: provider,
                  opacity: widget.opacity,
                  width: widget.width,
                  height: widget.height,
                  fit: widget.fit,
                  filterQuality: widget.filterQuality),
          errorWidget: (context, url, error) {
            _scheduleRetry(error);
            return _error(error);
          },
          placeholder: (context, url) => SizedBox(
              width: widget.width,
              height: widget.height,
              child: const Center(child: CircularProgressIndicator())));
    }
    return StreamBuilder(
        stream: _store.auth.authStateChanges(),
        initialData: _store.auth.currentUser,
        builder: (context, auth) {
          if (!auth.hasData) {
            _loadedUid = null;
            _bytes = null;
            return _error(StateError('Authentication required'));
          }
          if (_loadedUid != auth.data!.uid) {
            _loadedUid = auth.data!.uid;
            _bytes = _store.readPrivate(widget.url);
          }
          return FutureBuilder<Uint8List>(
              key: ValueKey('${auth.data!.uid}:${widget.url}:$_epoch'),
              future: _bytes,
              builder: (context, state) {
                if (state.hasError) {
                  _hasError = true;
                  _ensureLifecycleObserver();
                  return _error(state.error!);
                }
                if (!state.hasData) {
                  return SizedBox(
                      width: widget.width,
                      height: widget.height,
                      child: const Center(child: CircularProgressIndicator()));
                }
                if (_hasError) {
                  _hasError = false;
                  _removeLifecycleObserver();
                }
                return Image.memory(state.data!,
                    width: widget.width,
                    height: widget.height,
                    cacheWidth: decodeBounds.width,
                    cacheHeight: decodeBounds.height,
                    fit: widget.fit,
                    errorBuilder: widget.errorBuilder);
              });
        });
  }
}
