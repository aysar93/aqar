import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../models/campaign_model.dart';
import '../services/campaign_action_router.dart';
import '../services/campaign_service.dart';

/// Flagship Interactive Promotional Story Card inspired by the editorial multi-photo
/// reference video, harmonized with Aqar Al-Anbar's luxury Navy / Gold / Pearl palette.
class InteractiveStoryCampaignCard extends StatefulWidget {
  const InteractiveStoryCampaignCard({
    super.key,
    required this.campaign,
    this.isPreview = false,
    this.onCtaPressed,
    this.onDismissed,
  });

  final CampaignModel campaign;
  final bool isPreview;
  final VoidCallback? onCtaPressed;
  final VoidCallback? onDismissed;

  @override
  State<InteractiveStoryCampaignCard> createState() =>
      _InteractiveStoryCampaignCardState();
}

class _InteractiveStoryCampaignCardState
    extends State<InteractiveStoryCampaignCard>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late AnimationController _progressController;
  int _currentIndex = 0;
  bool _isPaused = false;
  bool _appInBackground = false;
  bool _handlingCta = false;
  bool _dismissed = false;
  bool _impressionSent = false;

  VideoPlayerController? _videoController;
  bool _videoReady = false;

  List<CampaignSlide> get _slides => widget.campaign.effectiveSlides;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _progressController = AnimationController(
      vsync: this,
      duration: _durationForSlide(0),
    )..addStatusListener(_onProgressStatus);

    _recordImpressionOnce();
    _initMediaForCurrentSlide();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _startProgressIfAllowed();
  }

  @override
  void didUpdateWidget(covariant InteractiveStoryCampaignCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldSlides = oldWidget.campaign.effectiveSlides;
    final idChanged = oldWidget.campaign.id != widget.campaign.id;
    final oldSlide = oldSlides.isNotEmpty
        ? oldSlides[_currentIndex.clamp(0, oldSlides.length - 1)]
        : null;
    final newSlide = _slides.isNotEmpty
        ? _slides[_currentIndex.clamp(0, _slides.length - 1)]
        : null;
    final activeSlideChanged = oldSlide?.id != newSlide?.id ||
        oldSlide?.mediaUrl != newSlide?.mediaUrl ||
        oldSlide?.mediaType != newSlide?.mediaType;

    if (idChanged) {
      _impressionSent = false;
      _dismissed = false;
      _recordImpressionOnce();
    }
    if (idChanged ||
        oldSlides.length != _slides.length ||
        activeSlideChanged) {
      _currentIndex = 0;
      _initMediaForCurrentSlide();
      _restartSlideProgress();
    } else if (oldWidget.campaign.playback.autoAdvance !=
        widget.campaign.playback.autoAdvance) {
      if (widget.campaign.playback.autoAdvance &&
          !_isPaused &&
          !_appInBackground) {
        _resumePlayback();
      } else {
        _pausePlayback();
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _appInBackground = true;
      _pausePlayback();
    } else if (state == AppLifecycleState.resumed) {
      _appInBackground = false;
      if (!_isPaused && !_dismissed) {
        _resumePlayback();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _progressController.removeStatusListener(_onProgressStatus);
    _progressController.dispose();
    _disposeVideo();
    super.dispose();
  }

  void _recordImpressionOnce() {
    if (widget.isPreview || _impressionSent || widget.campaign.id.isEmpty) {
      return;
    }
    _impressionSent = true;
    unawaited(CampaignService().recordImpression(widget.campaign.id));
  }

  Duration _durationForSlide(int index) {
    if (_slides.isEmpty) {
      return Duration(
        seconds: widget.campaign.playback.defaultImageDurationSeconds,
      );
    }
    final slide = _slides[index.clamp(0, _slides.length - 1)];
    final secs = slide.mediaType == CampaignMediaType.video
        ? math.min(
            slide.durationSeconds,
            widget.campaign.playback.maxVideoDurationSeconds,
          )
        : slide.durationSeconds;
    return Duration(seconds: secs.clamp(2, 30));
  }

  void _onProgressStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && mounted && !_isPaused) {
      _goToNextSlide();
    }
  }

  void _startProgressIfAllowed() {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (!widget.campaign.playback.autoAdvance ||
        reduceMotion ||
        _slides.length <= 1 ||
        _isPaused) {
      return;
    }
    final activeSlide = _slides.isNotEmpty
        ? _slides[_currentIndex.clamp(0, _slides.length - 1)]
        : null;
    if (activeSlide?.mediaType == CampaignMediaType.video && !_videoReady) {
      return;
    }
    if (!_progressController.isAnimating) {
      _progressController.forward();
    }
  }

  void _restartSlideProgress() {
    _progressController.stop();
    _progressController.duration = _durationForSlide(_currentIndex);
    _progressController.value = 0.0;
    if (mounted) _startProgressIfAllowed();
  }

  void _pausePlayback() {
    _progressController.stop();
    _videoController?.pause();
  }

  void _resumePlayback() {
    _startProgressIfAllowed();
    if (_videoReady && _videoController != null) {
      _videoController!.play();
    }
  }

  void _toggleManualPause() {
    setState(() => _isPaused = !_isPaused);
    if (_isPaused) {
      _pausePlayback();
    } else {
      _resumePlayback();
    }
  }

  void _goToNextSlide() {
    if (_slides.length <= 1) return;
    setState(() {
      _currentIndex = (_currentIndex + 1) % _slides.length;
    });
    _initMediaForCurrentSlide();
    _restartSlideProgress();
  }

  void _goToPreviousSlide() {
    if (_slides.length <= 1) return;
    setState(() {
      _currentIndex = (_currentIndex - 1 + _slides.length) % _slides.length;
    });
    _initMediaForCurrentSlide();
    _restartSlideProgress();
  }

  Future<void> _initMediaForCurrentSlide() async {
    _disposeVideo();
    if (_slides.isEmpty) return;
    final slide = _slides[_currentIndex.clamp(0, _slides.length - 1)];
    if (slide.mediaType != CampaignMediaType.video ||
        slide.mediaUrl.trim().isEmpty) {
      return;
    }

    final uri = Uri.tryParse(slide.mediaUrl.trim());
    if (uri == null || !uri.hasScheme) {
      if (mounted) setState(() => _videoReady = false);
      return;
    }

    VideoPlayerController? controller;
    try {
      controller = VideoPlayerController.networkUrl(uri);
      _videoController = controller;
      await controller.initialize().timeout(const Duration(seconds: 15));
      if (!mounted || _videoController != controller || _dismissed) {
        await controller.dispose();
        return;
      }
      await controller.setVolume(0.0); // Always muted by default
      await controller.setLooping(true);
      if (!mounted || _videoController != controller || _dismissed) {
        await controller.dispose();
        return;
      }
      setState(() {
        _videoReady = true;
      });
      _startProgressIfAllowed();
      final reduceMotion = MediaQuery.disableAnimationsOf(context) ||
          MediaQuery.accessibleNavigationOf(context);
      if (!_isPaused && !_appInBackground && !reduceMotion) {
        await controller.play();
      }
    } catch (_) {
      if (controller != null && _videoController == controller) {
        _videoController = null;
        unawaited(controller.dispose());
      }
      if (mounted) {
        setState(() {
          _videoReady = false;
        });
        _startProgressIfAllowed();
      }
    }
  }

  void _disposeVideo() {
    final c = _videoController;
    _videoController = null;
    _videoReady = false;
    if (c != null) {
      unawaited(c.dispose());
    }
  }

  /// Collects up to 3 image URLs for the signature tilted layered collage.
  List<String> _collageUrlsForSlide(CampaignSlide slide) {
    final urls = <String>[];
    if (slide.mediaType == CampaignMediaType.image &&
        slide.mediaUrl.isNotEmpty) {
      urls.add(slide.mediaUrl);
    }
    for (final extra in slide.extraImageUrls) {
      if (extra.isNotEmpty && !urls.contains(extra)) urls.add(extra);
    }
    // Pull complementary images from sibling image slides for rich editorial depth.
    if (urls.length < 3 && widget.campaign.playback.tiltedCollage) {
      for (var i = 1; i < _slides.length && urls.length < 3; i++) {
        final sibling = _slides[(_currentIndex + i) % _slides.length];
        if (sibling.mediaType == CampaignMediaType.image &&
            sibling.mediaUrl.isNotEmpty &&
            !urls.contains(sibling.mediaUrl)) {
          urls.add(sibling.mediaUrl);
        }
      }
    }
    return urls;
  }

  Future<void> _onTapCta() async {
    if (_handlingCta) return;
    if (widget.onCtaPressed != null) {
      widget.onCtaPressed!();
      return;
    }
    _handlingCta = true;
    _pausePlayback();
    try {
      await CampaignActionRouter.handleAction(
        context,
        widget.campaign,
        isPreview: widget.isPreview,
      );
    } finally {
      _handlingCta = false;
      if (mounted && !_isPaused && !_appInBackground && !_dismissed) {
        _resumePlayback();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_dismissed) return const SizedBox.shrink();

    final campaign = widget.campaign;
    final preset = campaign.themePreset;
    final slide = _slides.isNotEmpty
        ? _slides[_currentIndex.clamp(0, _slides.length - 1)]
        : null;

    final displayTitle = (slide?.title?.trim().isNotEmpty == true)
        ? slide!.title!.trim()
        : campaign.title;
    final displaySubtitle = (slide?.subtitle?.trim().isNotEmpty == true)
        ? slide!.subtitle!.trim()
        : (campaign.subtitle.trim().isNotEmpty
            ? campaign.subtitle.trim()
            : campaign.description.trim());
    final displayEyebrow = (slide?.badge?.trim().isNotEmpty == true)
        ? slide!.badge!.trim()
        : (campaign.eyebrow.trim().isNotEmpty
            ? campaign.eyebrow.trim()
            : campaign.displayTypeLabel);

    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return Directionality(
      textDirection: TextDirection.rtl,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 350;
          final minCardHeight = isNarrow ? 360.0 : 396.0;
          final mediaStageHeight = isNarrow ? 210.0 : 230.0;

          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: GestureDetector(
              onLongPressStart: campaign.playback.pauseOnInteraction
                  ? (_) => _pausePlayback()
                  : null,
              onLongPressEnd: campaign.playback.pauseOnInteraction
                  ? (_) {
                      if (!_isPaused) _resumePlayback();
                    }
                  : null,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(26),
                child: AnimatedContainer(
                  duration: reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 420),
                  constraints: BoxConstraints(minHeight: minCardHeight),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topRight,
                      end: Alignment.bottomLeft,
                      colors: preset.gradientColors,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF0F172A).withValues(alpha: 0.28),
                        blurRadius: 24,
                        offset: const Offset(0, 12),
                      ),
                    ],
                  ),
                  child: Stack(
                    children: [
                      // Soft geometric background glow circles (inspired by reference)
                      Positioned(
                        top: -55,
                        right: -45,
                        child: Container(
                          width: 220,
                          height: 220,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white.withValues(alpha: 0.08),
                          ),
                        ),
                      ),
                      Positioned(
                        bottom: -70,
                        left: -40,
                        child: Container(
                          width: 240,
                          height: 240,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: preset.accentColor.withValues(alpha: 0.14),
                          ),
                        ),
                      ),

                      // Non-overlapping vertical editorial flow: progress -> header -> media+CTA
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (campaign.playback.showProgressBar &&
                              _slides.length > 1)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                              child: _buildSegmentedProgressBar(),
                            ),
                          Padding(
                            padding: EdgeInsets.fromLTRB(
                              14,
                              campaign.playback.showProgressBar &&
                                      _slides.length > 1
                                  ? 10
                                  : 16,
                              18,
                              8,
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      if (displayEyebrow.isNotEmpty)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: preset.accentColor
                                                .withValues(alpha: 0.22),
                                            borderRadius:
                                                BorderRadius.circular(999),
                                            border: Border.all(
                                              color: preset.accentColor
                                                  .withValues(alpha: 0.45),
                                            ),
                                          ),
                                          child: Text(
                                            displayEyebrow,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontFamily: 'Cairo',
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              color: preset.accentColor,
                                            ),
                                          ),
                                        ),
                                      const SizedBox(height: 6),
                                      Text(
                                        displayTitle,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontFamily: 'Cairo',
                                          fontSize: isNarrow ? 19 : 22,
                                          fontWeight: FontWeight.w900,
                                          height: 1.2,
                                          color: Colors.white,
                                          shadows: [
                                            Shadow(
                                              color: Colors.black
                                                  .withValues(alpha: 0.35),
                                              blurRadius: 10,
                                              offset: const Offset(0, 2),
                                            ),
                                          ],
                                        ),
                                      ),
                                      if (displaySubtitle.isNotEmpty) ...[
                                        const SizedBox(height: 4),
                                        Text(
                                          displaySubtitle,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontFamily: 'Cairo',
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w500,
                                            height: 1.4,
                                            color: Colors.white
                                                .withValues(alpha: 0.88),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (_slides.length > 1)
                                      _glassIconButton(
                                        key: const Key('campaign_pause_btn'),
                                        icon: _isPaused
                                            ? Icons.play_arrow_rounded
                                            : Icons.pause_rounded,
                                        tooltip: _isPaused
                                            ? 'استئناف'
                                            : 'إيقاف مؤقت',
                                        onTap: _toggleManualPause,
                                      ),
                                    if (campaign.playback.allowDismiss) ...[
                                      const SizedBox(width: 6),
                                      _glassIconButton(
                                        key: const Key('campaign_dismiss_btn'),
                                        icon: Icons.close_rounded,
                                        tooltip: 'إغلاق',
                                        onTap: () {
                                          _pausePlayback();
                                          _disposeVideo();
                                          setState(() => _dismissed = true);
                                          widget.onDismissed?.call();
                                        },
                                      ),
                                    ],
                                  ],
                                ),
                              ],
                            ),
                          ),
                          SizedBox(
                            height: mediaStageHeight,
                            child: Stack(
                              children: [
                                Positioned.fill(
                                  bottom: 14,
                                  child: AnimatedSwitcher(
                                    duration: reduceMotion
                                        ? Duration.zero
                                        : const Duration(milliseconds: 380),
                                    switchInCurve: Curves.easeOutCubic,
                                    switchOutCurve: Curves.easeInCubic,
                                    transitionBuilder: (child, anim) {
                                      return FadeTransition(
                                        opacity: anim,
                                        child: ScaleTransition(
                                          scale: Tween<double>(
                                            begin: 0.94,
                                            end: 1.0,
                                          ).animate(anim),
                                          child: child,
                                        ),
                                      );
                                    },
                                    child: _buildMediaStage(
                                      key: ValueKey<String>(
                                        '${campaign.id}_slide_$_currentIndex',
                                      ),
                                      slide: slide,
                                      isNarrow: isNarrow,
                                      accent: preset.accentColor,
                                    ),
                                  ),
                                ),
                                if (_slides.length > 1) ...[
                                  Positioned(
                                    left: 10,
                                    top: mediaStageHeight * 0.36,
                                    child: _glassIconButton(
                                      key: const Key('campaign_next_slide_btn'),
                                      icon: Icons.chevron_left_rounded,
                                      tooltip: 'الشريحة التالية',
                                      onTap: _goToNextSlide,
                                    ),
                                  ),
                                  Positioned(
                                    right: 10,
                                    top: mediaStageHeight * 0.36,
                                    child: _glassIconButton(
                                      key: const Key('campaign_prev_slide_btn'),
                                      icon: Icons.chevron_right_rounded,
                                      tooltip: 'الشريحة السابقة',
                                      onTap: _goToPreviousSlide,
                                    ),
                                  ),
                                ],
                                Positioned(
                                  bottom: 14,
                                  right: 16,
                                  child: Material(
                                    color: const Color(0xFFF8FAFC),
                                    borderRadius: BorderRadius.circular(999),
                                    elevation: 6,
                                    shadowColor:
                                        Colors.black.withValues(alpha: 0.30),
                                    child: InkWell(
                                      key: Key('campaign_cta_${campaign.id}'),
                                      borderRadius: BorderRadius.circular(999),
                                      onTap: _onTapCta,
                                      child: Padding(
                                        padding: const EdgeInsets.fromLTRB(
                                          10,
                                          8,
                                          18,
                                          8,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            ConstrainedBox(
                                              constraints: BoxConstraints(
                                                maxWidth: isNarrow ? 150 : 190,
                                              ),
                                              child: Text(
                                                campaign.ctaText,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontFamily: 'Cairo',
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w800,
                                                  color: Color(0xFF0F172A),
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            Container(
                                              width: 30,
                                              height: 30,
                                              decoration: const BoxDecoration(
                                                shape: BoxShape.circle,
                                                color: Color(0xFF0F172A),
                                              ),
                                              child: const Icon(
                                                Icons.arrow_forward_rounded,
                                                size: 17,
                                                color: Color(0xFFC5A16B),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildSegmentedProgressBar() {
    return AnimatedBuilder(
      animation: _progressController,
      builder: (context, _) {
        return Row(
          children: List.generate(_slides.length, (i) {
            final double fill;
            if (i < _currentIndex) {
              fill = 1.0;
            } else if (i == _currentIndex) {
              fill = _progressController.value.clamp(0.0, 1.0);
            } else {
              fill = 0.0;
            }
            return Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2.5),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: SizedBox(
                    height: 3.5,
                    child: LinearProgressIndicator(
                      value: fill,
                      backgroundColor: Colors.white.withValues(alpha: 0.28),
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        Color(0xFFF8FAFC),
                      ),
                    ),
                  ),
                ),
              ),
            );
          }),
        );
      },
    );
  }

  Widget _buildMediaStage({
    required Key key,
    required CampaignSlide? slide,
    required bool isNarrow,
    required Color accent,
  }) {
    if (slide == null) {
      return Center(
        key: key,
        child: _fallbackArtwork(accent),
      );
    }

    // Video slide
    if (slide.mediaType == CampaignMediaType.video) {
      return Padding(
        key: key,
        padding: const EdgeInsets.fromLTRB(18, 22, 18, 58),
        child: _framedPolaroid(
          angle: widget.campaign.playback.tiltedCollage ? -0.03 : 0.0,
          child: _videoReady && _videoController != null
              ? Stack(
                  fit: StackFit.expand,
                  children: [
                    FittedBox(
                      fit: BoxFit.cover,
                      child: SizedBox(
                        width: _videoController!.value.size.width > 0
                            ? _videoController!.value.size.width
                            : 16.0,
                        height: _videoController!.value.size.height > 0
                            ? _videoController!.value.size.height
                            : 9.0,
                        child: VideoPlayer(_videoController!),
                      ),
                    ),
                    Positioned(
                      top: 8,
                      left: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.volume_off_rounded,
                                size: 13, color: Colors.white),
                            SizedBox(width: 4),
                            Text(
                              'فيديو',
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 10.5,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                )
              : (slide.thumbnailUrl != null &&
                      slide.thumbnailUrl!.trim().isNotEmpty)
                  ? _networkImage(slide.thumbnailUrl!.trim(), accent)
                  : _fallbackArtwork(accent, isVideo: true),
        ),
      );
    }

    // Multi-image tilted collage (reference video signature look!)
    final urls = _collageUrlsForSlide(slide);
    if (urls.isEmpty) {
      return Center(key: key, child: _fallbackArtwork(accent));
    }

    if (urls.length == 1) {
      return Padding(
        key: key,
        padding: const EdgeInsets.fromLTRB(22, 24, 22, 60),
        child: _framedPolaroid(
          angle: widget.campaign.playback.tiltedCollage ? -0.045 : 0.0,
          child: _networkImage(urls.first, accent),
        ),
      );
    }

    // 2 or 3+ photos: iconic staggered tilted polaroid collage
    final tilt = widget.campaign.playback.tiltedCollage;
    return Stack(
      key: key,
      clipBehavior: Clip.none,
      children: [
        // Main large tilted photo on the left
        Positioned(
          left: isNarrow ? 12 : 18,
          bottom: 4,
          width: isNarrow ? 155 : 178,
          height: isNarrow ? 175 : 204,
          child: _framedPolaroid(
            angle: tilt ? -0.07 : 0.0,
            child: _networkImage(urls[0], accent),
          ),
        ),
        // Secondary medium tilted photo on the right above CTA
        Positioned(
          right: isNarrow ? 14 : 20,
          bottom: 58,
          width: isNarrow ? 116 : 132,
          height: isNarrow ? 104 : 118,
          child: _framedPolaroid(
            angle: tilt ? 0.08 : 0.0,
            child: _networkImage(urls[1], accent),
          ),
        ),
        // Optional third accent mini-photo top-left
        if (urls.length >= 3)
          Positioned(
            left: isNarrow ? 18 : 26,
            top: 0,
            width: isNarrow ? 76 : 86,
            height: isNarrow ? 72 : 82,
            child: _framedPolaroid(
              angle: tilt ? 0.11 : 0.0,
              borderWidth: 3.5,
              child: _networkImage(urls[2], accent),
            ),
          ),
      ],
    );
  }

  Widget _framedPolaroid({
    required double angle,
    required Widget child,
    double borderWidth = 4.5,
  }) {
    return Transform.rotate(
      angle: angle,
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: const Color(0xFFF8FAFC),
            width: borderWidth,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.28),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(15),
          child: child,
        ),
      ),
    );
  }

  Widget _networkImage(String url, Color accent) {
    return CachedNetworkImage(
      imageUrl: url,
      fit: BoxFit.cover,
      placeholder: (_, __) => Container(
        color: const Color(0xFF1E293B),
        child: Center(
          child: Icon(
            Icons.apartment_rounded,
            color: accent.withValues(alpha: 0.45),
            size: 32,
          ),
        ),
      ),
      errorWidget: (_, __, ___) => _fallbackArtwork(accent),
    );
  }

  Widget _fallbackArtwork(Color accent, {bool isVideo = false}) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            const Color(0xFF0F172A),
            const Color(0xFF1E293B).withValues(alpha: 0.9),
          ],
        ),
      ),
      child: Center(
        child: Icon(
          isVideo ? Icons.play_circle_outline_rounded : Icons.domain_rounded,
          color: accent,
          size: 46,
        ),
      ),
    );
  }

  Widget _glassIconButton({
    Key? key,
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.black.withValues(alpha: 0.34),
        shape: const CircleBorder(),
        child: InkWell(
          key: key,
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Icon(icon, size: 18, color: Colors.white),
          ),
        ),
      ),
    );
  }
}

/// Drops into any HomeScreen section slot and renders ONLY active, eligible campaigns
/// assigned to [placement] (zero height when none match).
class HomeCampaignPlacementSlot extends StatelessWidget {
  const HomeCampaignPlacementSlot({
    super.key,
    required this.placement,
    required this.viewer,
    this.service,
    this.prefetchedCampaigns,
    this.impressionCounts = const {},
    this.lastSeenMap = const {},
  });

  final CampaignPlacement placement;
  final CampaignViewerContext viewer;
  final CampaignService? service;

  /// When provided (e.g. from a single shared HomeScreen subscription), avoids
  /// opening redundant Firestore snapshot listeners per slot.
  final List<CampaignModel>? prefetchedCampaigns;
  final Map<String, int> impressionCounts;
  final Map<String, DateTime> lastSeenMap;

  Widget _buildFromList(List<CampaignModel>? all) {
    if (all == null || all.isEmpty) return const SizedBox.shrink();

    final eligible = CampaignEligibilityEngine.filterForPlacement(
      all,
      placement: placement,
      viewer: viewer,
      impressionCounts: impressionCounts,
      lastSeenMap: lastSeenMap,
    );
    if (eligible.isEmpty) return const SizedBox.shrink();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: eligible
          .map(
            (campaign) => InteractiveStoryCampaignCard(
              key: ValueKey<String>('home_campaign_${campaign.id}'),
              campaign: campaign,
            ),
          )
          .toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (prefetchedCampaigns != null) {
      return _buildFromList(prefetchedCampaigns);
    }
    final svc = service ?? CampaignService();
    return StreamBuilder<List<CampaignModel>>(
      stream: svc.watchPublishedCampaigns(),
      builder: (context, snapshot) => _buildFromList(snapshot.data),
    );
  }
}
