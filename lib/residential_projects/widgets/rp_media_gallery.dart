import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:photo_view/photo_view.dart';
import 'package:photo_view/photo_view_gallery.dart';
import 'package:video_player/video_player.dart';
import '../models/rp_models.dart';
import 'rp_crystal_theme.dart';

/// Hero image carousel matching the reference design:
/// - Overlaid circular Back (RTL start), Share & Favorite (RTL end)
/// - Bottom-center frosted pill with Map button + total media count + dots
/// - Tap opens fullscreen zoomable gallery
class RpHeroGallery extends StatefulWidget {
  const RpHeroGallery({
    super.key,
    required this.images,
    required this.totalMediaCount,
    required this.isFavorite,
    required this.onBack,
    required this.onShare,
    required this.onToggleFavorite,
    required this.onOpenMap,
    this.showTopActions = true,
  });

  final List<String> images;
  final int totalMediaCount;
  final bool isFavorite;
  final VoidCallback onBack;
  final VoidCallback onShare;
  final VoidCallback onToggleFavorite;
  final VoidCallback onOpenMap;
  final bool showTopActions;

  @override
  State<RpHeroGallery> createState() => _RpHeroGalleryState();
}

class _RpHeroGalleryState extends State<RpHeroGallery> {
  final PageController _pageCtrl = PageController();
  int _index = 0;

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  void _openFullscreen(int initialIndex) {
    if (widget.images.isEmpty) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RpFullscreenGalleryScreen(
          images: widget.images,
          initialIndex: initialIndex,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasImages = widget.images.isNotEmpty;
    final count = widget.totalMediaCount > 0
        ? widget.totalMediaCount
        : widget.images.length;

    return SizedBox(
      height: 310,
      width: double.infinity,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (!hasImages)
            Container(
              color: RpPalette.navy.withValues(alpha: 0.90),
              child: const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.apartment_outlined,
                      size: 54,
                      color: RpPalette.iconOnDark,
                    ),
                    SizedBox(height: 8),
                    Text(
                      'لم تُضف صور للمجمع بعد',
                      style: TextStyle(color: RpPalette.iconOnDark, fontSize: 13),
                    ),
                  ],
                ),
              ),
            )
          else if (widget.images.length == 1)
            GestureDetector(
              onTap: () => _openFullscreen(0),
              child: _HeroCoverTile(url: widget.images[0]),
            )
          else
            Directionality(
              textDirection: TextDirection.rtl,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Main image on the RIGHT (RTL start)
                  Expanded(
                    flex: 2,
                    child: GestureDetector(
                      onTap: () => _openFullscreen(0),
                      child: _HeroCoverTile(url: widget.images[0]),
                    ),
                  ),
                  const SizedBox(width: 2),
                  // Additional images on the LEFT (RTL end)
                  Expanded(
                    flex: 1,
                    child: widget.images.length == 2
                        ? GestureDetector(
                            onTap: () => _openFullscreen(1),
                            child: _HeroCoverTile(url: widget.images[1]),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(
                                child: GestureDetector(
                                  onTap: () => _openFullscreen(1),
                                  child: _HeroCoverTile(url: widget.images[1]),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Expanded(
                                child: GestureDetector(
                                  onTap: () => _openFullscreen(2),
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      _HeroCoverTile(url: widget.images[2]),
                                      if (widget.images.length > 3)
                                        Container(
                                          color: Colors.black
                                              .withValues(alpha: 0.48),
                                          alignment: Alignment.center,
                                          child: Text(
                                            '+${widget.images.length - 3}',
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontWeight: FontWeight.bold,
                                              fontSize: 16,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
          // Top subtle scrim
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 92,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      RpPalette.navy.withValues(alpha: 0.50),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
          // Top Overlaid Actions (RTL: Back on start/right, Share & Fav on end/left)
          if (widget.showTopActions)
            Positioned(
              top: MediaQuery.of(context).padding.top + 8,
              left: 14,
              right: 14,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _HeroCircleAction(
                    tooltip: 'رجوع',
                    icon: Icons.arrow_back_rounded,
                    onTap: widget.onBack,
                  ),
                  Row(
                    children: [
                      _HeroCircleAction(
                        tooltip: 'مشاركة المجمع',
                        icon: Icons.share_outlined,
                        onTap: widget.onShare,
                      ),
                      const SizedBox(width: 8),
                      _HeroCircleAction(
                        tooltip: 'المفضلة',
                        icon: widget.isFavorite
                            ? Icons.favorite_outlined
                            : Icons.favorite_border_outlined,
                        isActive: widget.isFavorite,
                        onTap: widget.onToggleFavorite,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          // Bottom-center Map + Photo Count pills + Page dots
          Positioned(
            bottom: 12,
            left: 16,
            right: 16,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    RpCrystalBadge(
                      label: '$count',
                      icon: Icons.photo_library_outlined,
                      onTap: hasImages ? () => _openFullscreen(_index) : null,
                    ),
                    const SizedBox(width: 8),
                    RpCrystalBadge(
                      label: 'الخريطة',
                      icon: Icons.near_me_outlined,
                      onTap: widget.onOpenMap,
                    ),
                  ],
                ),
                if (widget.images.length > 1) ...[
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var i = 0; i < widget.images.length && i < 8; i++)
                        Container(
                          width: i == _index ? 18 : 7,
                          height: 6,
                          margin: const EdgeInsets.symmetric(horizontal: 2.5),
                          decoration: BoxDecoration(
                            color: i == _index
                                ? RpPalette.gold
                                : Colors.white.withValues(alpha: 0.65),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroCoverTile extends StatelessWidget {
  const _HeroCoverTile({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    return CachedNetworkImage(
      imageUrl: url,
      fit: BoxFit.cover,
      placeholder: (_, __) => Container(
        color: RpPalette.navy.withValues(alpha: 0.25),
        child: const Center(child: CircularProgressIndicator()),
      ),
      errorWidget: (_, __, ___) => Container(
        color: RpPalette.navy.withValues(alpha: 0.85),
        child: const Center(
          child: Icon(
            Icons.broken_image_outlined,
            size: 36,
            color: RpPalette.iconOnDark,
          ),
        ),
      ),
    );
  }
}

class _HeroCircleAction extends StatelessWidget {
  const _HeroCircleAction({
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.isActive = false,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: RpCrystalIcon(
            icon: icon,
            boxSize: 40,
            borderRadius: 20,
            isActive: isActive,
          ),
        ),
      ),
    );
  }
}

class RpFullscreenGalleryScreen extends StatefulWidget {
  const RpFullscreenGalleryScreen({
    super.key,
    required this.images,
    this.initialIndex = 0,
  });

  final List<String> images;
  final int initialIndex;

  @override
  State<RpFullscreenGalleryScreen> createState() =>
      _RpFullscreenGalleryScreenState();
}

class _RpFullscreenGalleryScreenState extends State<RpFullscreenGalleryScreen> {
  late final PageController _ctrl =
      PageController(initialPage: widget.initialIndex);
  late int _current = widget.initialIndex;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: Text('صورة ${_current + 1} من ${widget.images.length}'),
        ),
        body: PhotoViewGallery.builder(
          pageController: _ctrl,
          itemCount: widget.images.length,
          onPageChanged: (i) => setState(() => _current = i),
          builder: (_, i) => PhotoViewGalleryPageOptions(
            imageProvider: CachedNetworkImageProvider(widget.images[i]),
            minScale: PhotoViewComputedScale.contained,
            maxScale: PhotoViewComputedScale.covered * 2.5,
          ),
          loadingBuilder: (_, __) =>
              const Center(child: CircularProgressIndicator()),
        ),
      ),
    );
  }
}

class RpVideoPlayerCard extends StatefulWidget {
  const RpVideoPlayerCard({
    super.key,
    required this.url,
    required this.title,
    this.category = '',
  });

  final String url;
  final String title;
  final String category;

  @override
  State<RpVideoPlayerCard> createState() => _RpVideoPlayerCardState();
}

class _RpVideoPlayerCardState extends State<RpVideoPlayerCard> {
  VideoPlayerController? _ctrl;
  bool _initialized = false;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    final uri = Uri.tryParse(widget.url);
    if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https')) {
      _ctrl = VideoPlayerController.networkUrl(uri)
        ..initialize().then((_) {
          if (mounted) setState(() => _initialized = true);
        }).catchError((_) {
          if (mounted) setState(() => _error = true);
        });
    } else {
      _error = true;
    }
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final iconColor = RpPalette.iconColor(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: _initialized && _ctrl!.value.aspectRatio > 0
                ? _ctrl!.value.aspectRatio
                : 16 / 9,
            child: _error
                ? Container(
                    color: RpPalette.navy.withValues(alpha: 0.12),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.videocam_off_outlined,
                              size: 32, color: iconColor),
                          const SizedBox(height: 6),
                          const Text('تعذر تحميل الفيديو حالياً',
                              style: TextStyle(fontSize: 12)),
                        ],
                      ),
                    ),
                  )
                : !_initialized
                    ? const Center(child: CircularProgressIndicator())
                    : Stack(
                        alignment: Alignment.center,
                        children: [
                          VideoPlayer(_ctrl!),
                          IconButton(
                            onPressed: () {
                              setState(() {
                                if (_ctrl!.value.isPlaying) {
                                  _ctrl!.pause();
                                } else {
                                  _ctrl!.play();
                                }
                              });
                            },
                            icon: RpCrystalIcon(
                              icon: _ctrl!.value.isPlaying
                                  ? Icons.pause_outlined
                                  : Icons.play_arrow_outlined,
                              boxSize: 48,
                              borderRadius: 24,
                              onDarkBackground: true,
                            ),
                          ),
                        ],
                      ),
          ),
          ListTile(
            leading: const RpCrystalIcon(
              icon: Icons.play_circle_outline,
              boxSize: 38,
            ),
            title: Text(widget.title.isEmpty ? 'فيديو المجمع' : widget.title),
            subtitle:
                widget.category.isNotEmpty ? Text(widget.category) : null,
          ),
        ],
      ),
    );
  }
}

class RpMediaGalleryEntry {
  final String categoryKey; // photos | videos | plans | milestones | amenities
  final String title;
  final String url;
  final bool isVideo;
  final bool isPlan;

  const RpMediaGalleryEntry({
    required this.categoryKey,
    required this.title,
    required this.url,
    this.isVideo = false,
    this.isPlan = false,
  });
}

/// Categorized horizontal media gallery for Complex Details:
/// الكل | الصور | الفيديوهات | المخططات | مراحل الإنشاء | المرافق
class RpCategorizedMediaGallery extends StatefulWidget {
  const RpCategorizedMediaGallery({
    super.key,
    required this.entries,
    required this.onOpenPlan,
  });

  final List<RpMediaGalleryEntry> entries;
  final VoidCallback onOpenPlan;

  @override
  State<RpCategorizedMediaGallery> createState() =>
      _RpCategorizedMediaGalleryState();
}

class _RpCategorizedMediaGalleryState extends State<RpCategorizedMediaGallery> {
  String _selectedCat = 'all';

  static const _tabs = [
    MapEntry('all', 'الكل'),
    MapEntry('photos', 'الصور'),
    MapEntry('videos', 'الفيديوهات'),
    MapEntry('plans', 'المخططات'),
    MapEntry('milestones', 'مراحل الإنشاء'),
    MapEntry('amenities', 'المرافق'),
  ];

  @override
  Widget build(BuildContext context) {
    if (widget.entries.isEmpty) return const SizedBox.shrink();
    final filtered = _selectedCat == 'all'
        ? widget.entries
        : widget.entries.where((e) => e.categoryKey == _selectedCat).toList();
    final photoUrls = widget.entries
        .where((e) => !e.isVideo && !e.isPlan && e.url.isNotEmpty)
        .map((e) => e.url)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'معرض المجمع والمخططات (${widget.entries.length})',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final t in _tabs)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: ChoiceChip(
                    label: Text(t.value),
                    selected: _selectedCat == t.key,
                    selectedColor: RpPalette.gold,
                    onSelected: (_) => setState(() => _selectedCat = t.key),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (filtered.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('لا توجد عناصر في هذا التصنيف حالياً.',
                style: TextStyle(fontSize: 12)),
          )
        else
          SizedBox(
            height: 146,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: filtered.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (_, i) {
                final item = filtered[i];
                return SizedBox(
                  width: 164,
                  child: Card(
                    clipBehavior: Clip.antiAlias,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                    child: InkWell(
                      onTap: () {
                        if (item.isPlan) {
                          widget.onOpenPlan();
                        } else if (item.isVideo) {
                          showDialog<void>(
                            context: context,
                            builder: (_) => Directionality(
                              textDirection: TextDirection.rtl,
                              child: Dialog(
                                child: RpVideoPlayerCard(
                                  url: item.url,
                                  title: item.title,
                                ),
                              ),
                            ),
                          );
                        } else {
                          final idx = photoUrls.indexOf(item.url);
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => RpFullscreenGalleryScreen(
                                images: photoUrls.isEmpty
                                    ? [item.url]
                                    : photoUrls,
                                initialIndex: idx < 0 ? 0 : idx,
                              ),
                            ),
                          );
                        }
                      },
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (!item.isVideo && item.url.isNotEmpty)
                            CachedNetworkImage(
                              imageUrl: item.url,
                              fit: BoxFit.cover,
                              errorWidget: (_, __, ___) => Container(
                                color: RpPalette.navy.withValues(alpha: 0.8),
                                child: const Icon(Icons.broken_image_outlined,
                                    color: RpPalette.iconOnDark),
                              ),
                            )
                          else
                            Container(
                              color: RpPalette.navy,
                              child: Icon(
                                item.isVideo
                                    ? Icons.play_circle_outline
                                    : Icons.map_outlined,
                                size: 38,
                                color: RpPalette.iconOnDark,
                              ),
                            ),
                          Positioned(
                            bottom: 0,
                            left: 0,
                            right: 0,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 6),
                              color: RpPalette.navy.withValues(alpha: 0.72),
                              child: Text(
                                item.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}
