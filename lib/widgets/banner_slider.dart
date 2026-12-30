import '../widgets/media_image.dart';
import '../bookings/booking_page_indicator.dart';
import 'package:carousel_slider/carousel_slider.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../banners/banner_model.dart';
import '../bookings/booking_media_image.dart';
import '../banners/banner_service.dart';
import '../office/screens/office_profile_screen.dart';
import '../services/property_service.dart';
import '../screens/property_details.dart';

class BannerSlider extends StatefulWidget {
  const BannerSlider(
      {super.key,
      this.stream,
      this.onBookingVenue,
      this.onBannerTap,
      this.customTagLabel,
      this.compactPadding = false,
      this.imageBuilder,
      this.accentColor});

  final Future<void> Function(String id, String category)? onBookingVenue;
  final void Function(BannerModel banner)? onBannerTap;
  final String? customTagLabel;
  final bool compactPadding;

  final Stream<List<BannerModel>>? stream;
  final Widget Function(BannerModel)? imageBuilder;
  final Color? accentColor;

  @override
  State<BannerSlider> createState() => _BannerSliderState();
}

class _BannerSliderState extends State<BannerSlider>
    with SingleTickerProviderStateMixin {
  // مهم جدًا:
  // لا ننشئ Stream داخل build حتى لا يعود Carousel
  // إلى البنر الأول عند إعادة البناء.
  late final Stream<List<BannerModel>> _bannersStream;

  int _currentIndex = 0;
  List<BannerModel> _lastBanners = const [];
  final _pages = CarouselSliderController();
  bool _bookingFocused = false;

  @override
  void initState() {
    super.initState();

    // Retain metadata offline; public image widgets persist bytes and retry.
    _bannersStream = (widget.stream ?? BannerService.activeBanners()).map(
      (banners) => banners.where((b) {
        if (widget.imageBuilder != null ||
            widget.onBookingVenue != null ||
            widget.onBannerTap != null) {
          return true;
        }
        final uri = Uri.tryParse(b.imageUrl.trim());
        return uri != null &&
            ['https', 'http'].contains(uri.scheme) &&
            uri.host.isNotEmpty;
      }).toList(),
    );
  }

  Future<void> _openBanner(BannerModel banner) async {
    if (widget.onBannerTap != null) {
      widget.onBannerTap!(banner);
      return;
    }
    final target = banner.targetId.trim();
    if (target.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text('الرابط غير متوفر حالياً'),
              duration: Duration(seconds: 2),
            ),
          );
      }
      return;
    }

    if (widget.onBookingVenue != null) {
      if (['chalet', 'hall', 'farm'].contains(banner.type)) {
        try {
          await widget.onBookingVenue!(target, banner.type);
        } catch (_) {
          if (mounted) {
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(
                const SnackBar(
                  content: Text('المكان غير متاح حالياً'),
                  duration: Duration(seconds: 2),
                ),
              );
          }
        }
        return;
      }
      if (banner.type != 'external') {
        if (mounted) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              const SnackBar(
                content: Text('الرابط غير متوفر حالياً'),
                duration: Duration(seconds: 2),
              ),
            );
        }
        return;
      }
      final uri = Uri.tryParse(target);
      if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              const SnackBar(
                content: Text('الرابط غير متوفر حالياً'),
                duration: Duration(seconds: 2),
              ),
            );
        }
        return;
      }
    }

    switch (banner.type) {
      case 'external':
        final uri = Uri.tryParse(target);

        if (uri != null && await canLaunchUrl(uri)) {
          await launchUrl(
            uri,
            mode: LaunchMode.externalApplication,
          );
        }

        return;

      case 'office':
        if (target.isEmpty || !mounted) return;

        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => OfficeProfileScreen(
              officeId: target,
            ),
          ),
        );

        return;

      case 'property':
      default:
        if (target.isEmpty) return;

        try {
          final property = await PropertyService.getPropertyById(target);

          if (!mounted || property == null) return;

          await Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => PropertyDetails(
                property: property,
                imageUrl: property.imageUrl,
                title: property.title,
                location: property.location,
                price: property.price.toString(),
                rooms: property.rooms,
                bathrooms: property.bathrooms,
                area: property.area,
                livingRooms: property.livingRooms,
                parking: property.parking,
                description: property.description,
                ownerPhone: property.ownerPhone,
                ownerWhatsapp: property.ownerWhatsapp,
                publisherUid: property.publisherUid,
                publisherName: property.publisherName,
                publisherEmail: property.publisherEmail,
                publisherPhone: property.publisherPhone,
                publisherWhatsapp: property.publisherWhatsapp,
                images: property.images,
                features: property.features,
                documentType: property.documentType,
                furnitureStatus: property.furnitureStatus,
                propertyType: property.propertyType,
                adType: property.adType,
                city: property.city,
                areaName: property.areaName,
                landmark: property.landmark,
                latitude: property.latitude,
                longitude: property.longitude,
                isVerified: property.isVerified,
                isFeatured: property.isFeatured,
                availabilityStatus: property.availabilityStatus,
                views: property.views,
                createdAt: property.createdAt,
                buildYear: property.buildYear,
                propertyNumber: property.propertyNumber,
                docId: property.id,
                isFavorite: property.isFavorite,
              ),
            ),
          );
        } catch (_) {
          if (!mounted) return;

          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              const SnackBar(
                content: Text(
                  'تعذر فتح الإعلان حاليًا.',
                ),
              ),
            );
        }

        return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;

    // الارتفاع الأصلي للبنر.
    // ارتفاع موحد يطابق البنر الأساسي
    final bannerHeight = (width * 0.32).clamp(115.0, 155.0);

    return StreamBuilder<List<BannerModel>>(
      stream: _bannersStream,
      builder: (context, snapshot) {
        // A transient stream error must not discard known public metadata.
        // A successful empty snapshot still removes deleted/deactivated banners.
        if (snapshot.hasData && !snapshot.hasError) {
          _lastBanners = snapshot.data!;
        }
        final banners = _lastBanners;
        if (banners.isEmpty) {
          return const SizedBox.shrink();
        }
        final double measuredHeight = bannerHeight;
        // final totalHeight = measuredHeight + (banners.length > 1 ? 38.0 : 0.0);

        // حماية المؤشر من الخروج عن عدد البنرات.
        if (banners.length <= 1) {
          _currentIndex = 0;
        } else if (_currentIndex >= banners.length) {
          _currentIndex = 0;
        }

        return Focus(
            onFocusChange: (focus) {
              if (mounted && widget.onBookingVenue != null)
                setState(() => _bookingFocused = focus);
            },
            child: Padding(
                padding: widget.compactPadding
                    ? const EdgeInsets.symmetric(vertical: 4)
                    : widget.onBookingVenue != null
                        ? const EdgeInsets.only(top: 10, bottom: 4)
                        : EdgeInsets.symmetric(
                            vertical: MediaQuery.sizeOf(context).width >
                                    MediaQuery.sizeOf(context).height
                                ? 10.0
                                : 24.0,
                          ),
                child: AnimatedSize(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: SizedBox(
                    // height: totalHeight,
                    width: double.infinity,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          height: measuredHeight,
                          width: double.infinity,
                          child: CarouselSlider.builder(
                            carouselController: _pages,
                            itemCount: banners.length,
                            itemBuilder: (
                              context,
                              index,
                              realIndex,
                            ) {
                              final banner = banners[index];

                              return Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                ),
                                child: _ReferenceBannerCard(
                                  banner: banner,
                                  imageBuilder: widget.imageBuilder,
                                  accentColor: widget.accentColor,
                                  customTagLabel: widget.customTagLabel,
                                  onTap: () => _openBanner(banner),
                                ),
                              );
                            },
                            options: CarouselOptions(
                              height: measuredHeight,
                              viewportFraction: banners.length > 1 ? 0.91 : 1.0,
                              enlargeCenterPage: false,
                              padEnds: true,
                              enableInfiniteScroll: banners.length > 1,
                              autoPlay: banners.length > 1 &&
                                  (widget.onBookingVenue == null ||
                                      (!MediaQuery.disableAnimationsOf(
                                              context) &&
                                          !_bookingFocused)),
                              autoPlayInterval: const Duration(seconds: 5),
                              autoPlayAnimationDuration:
                                  const Duration(milliseconds: 650),
                              autoPlayCurve: Curves.easeOutCubic,
                              onPageChanged: (
                                index,
                                reason,
                              ) {
                                if (!mounted) return;

                                if (_currentIndex != index) {
                                  setState(() {
                                    _currentIndex = index;
                                  });
                                }
                              },
                            ),
                          ),
                        ),

                        // ==================================================
                        // المؤشر
                        // ==================================================
                        if (banners.length > 1) const SizedBox(height: 7),

                        if (banners.length > 1 && widget.onBookingVenue != null)
                          BookingPageIndicator(
                              count: banners.length,
                              page: _currentIndex,
                              accent:
                                  widget.accentColor ?? const Color(0xFFC5A16B),
                              onPage: (i) => _pages.animateToPage(i,
                                  duration:
                                      MediaQuery.disableAnimationsOf(context)
                                          ? Duration.zero
                                          : const Duration(milliseconds: 250)))
                        else if (banners.length > 1)
                          _ReferenceIndicator(
                            count: banners.length,
                            currentIndex: _currentIndex,
                            accentColor: widget.accentColor,
                          ),
                      ],
                    ),
                  ),
                )));
      },
    );
  }
}

class _ReferenceBannerCard extends StatelessWidget {
  const _ReferenceBannerCard({
    required this.banner,
    required this.onTap,
    this.imageBuilder,
    this.accentColor,
    this.customTagLabel,
  });

  final BannerModel banner;
  final Widget Function(BannerModel)? imageBuilder;
  final Color? accentColor;
  final String? customTagLabel;
  final VoidCallback onTap;

  String get _label {
    if (customTagLabel != null && customTagLabel!.trim().isNotEmpty) {
      return customTagLabel!.trim();
    }
    switch (banner.type) {
      case 'office':
        return 'مكتب عقاري';

      case 'external':
        return 'إعلان';

      default:
        return 'مميز';
    }
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.13),
                blurRadius: 14,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (imageBuilder != null)
                  imageBuilder!(banner)
                else if (banner.mediaId != null)
                  BookingMediaImage(url: banner.imageUrl)
                else
                  _BannerImage(imageUrl: banner.imageUrl),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: [
                        0.0,
                        0.38,
                        0.72,
                        1.0,
                      ],
                      colors: [
                        Color(0x0A000000),
                        Color(0x22000000),
                        Color(0x9A000000),
                        Color(0xEB000000),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  top: 10,
                  right: 11,
                  child: _BannerTag(
                    label: _label,
                  ),
                ),
                Positioned(
                  left: 14,
                  right: 14,
                  bottom: 12,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (banner.title.trim().isNotEmpty)
                              Text(
                                banner.title.trim(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: const Color(0xFFC5A16B),
                                  fontSize: accentColor != null ? 15 : 17,
                                  height: 1.25,
                                  fontWeight: accentColor != null
                                      ? FontWeight.w700
                                      : FontWeight.w900,
                                  shadows: const [
                                    Shadow(
                                      color: Color(0xB3000000),
                                      blurRadius: 6,
                                      offset: Offset(0, 1),
                                    ),
                                  ],
                                ),
                              ),
                            if (banner.subtitle.trim().isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                banner.subtitle.trim(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10.5,
                                  height: 1.25,
                                  fontWeight: FontWeight.w500,
                                  shadows: [
                                    Shadow(
                                      color: Color(0x99000000),
                                      blurRadius: 5,
                                      offset: Offset(0, 1),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (banner.effectiveCtaText != null) ...[
                        const SizedBox(width: 8),
                        _BannerCta(
                          label: banner.effectiveCtaText!,
                          color: primary,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BannerImage extends StatelessWidget {
  const _BannerImage({
    required this.imageUrl,
  });

  final String imageUrl;

  @override
  Widget build(BuildContext context) {
    if (imageUrl.trim().isEmpty) {
      return Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF0F172A), Color(0xFF1E293B), Color(0xFF334155)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        alignment: Alignment.center,
        child: const Icon(
          Icons.holiday_village_rounded,
          size: 48,
          color: Color(0xFFC5A16B),
        ),
      );
    }

    return MediaImage(
      imageUrl,
      fit: BoxFit.cover,
      filterQuality: FilterQuality.high,
      errorBuilder: (_, __, ___) {
        return Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF0F172A), Color(0xFF1E293B)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          alignment: Alignment.center,
          child: const Icon(
            Icons.holiday_village_rounded,
            size: 48,
            color: Color(0xFFC5A16B),
          ),
        );
      },
      loadingBuilder: (
        context,
        child,
        progress,
      ) {
        if (progress == null) return child;

        return Container(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          alignment: Alignment.center,
          child: const SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
              strokeWidth: 2,
            ),
          ),
        );
      },
    );
  }
}

class _BannerTag extends StatelessWidget {
  const _BannerTag({
    required this.label,
  });

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 8,
        vertical: 4,
      ),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.38),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.18),
        ),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _BannerCta extends StatelessWidget {
  const _BannerCta({
    required this.label,
    required this.color,
  });

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final trimmed = label.trim();
    if (trimmed.isEmpty) return const SizedBox.shrink();
    return Container(
      constraints: const BoxConstraints(
        minWidth: 68,
        minHeight: 32,
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: 6,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            trimmed,
            style: TextStyle(
              color: Colors.black.withValues(alpha: 0.88),
              fontSize: 10,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(width: 3),
          Icon(
            Icons.arrow_back_rounded,
            size: 14,
            color: color,
          ),
        ],
      ),
    );
  }
}

class _ReferenceIndicator extends StatelessWidget {
  const _ReferenceIndicator({
    required this.count,
    required this.currentIndex,
    this.accentColor,
  });

  final int count;
  final int currentIndex;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(
        count,
        (index) {
          final selected = index == currentIndex;

          return AnimatedContainer(
            duration: const Duration(milliseconds: 240),
            margin: const EdgeInsets.symmetric(
              horizontal: 2,
            ),
            width: selected ? 19 : 5,
            height: 5,
            decoration: BoxDecoration(
              color: selected
                  ? accentColor ?? const Color(0xFFC5A16B)
                  : Theme.of(context).colorScheme.outlineVariant,
              borderRadius: BorderRadius.circular(20),
            ),
          );
        },
      ),
    );
  }
}
