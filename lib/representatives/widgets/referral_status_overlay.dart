import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Supported visual states for referral code verification feedback.
enum ReferralStatusType {
  success,
  error,
  pending,
  info,
  loading,
}

/// Immutable payload describing a referral status overlay presentation.
class ReferralStatusPayload {
  const ReferralStatusPayload({
    required this.type,
    required this.title,
    required this.message,
    this.referralCode,
    this.representativeName,
    this.autoDismissDuration,
  });

  final ReferralStatusType type;
  final String title;
  final String message;
  final String? referralCode;
  final String? representativeName;
  final Duration? autoDismissDuration;

  String get dedupeKey =>
      '${type.name}|${(referralCode ?? '').trim().toUpperCase()}|$title';

  factory ReferralStatusPayload.success({
    String? referralCode,
    String? representativeName,
    Duration? autoDismissDuration,
  }) {
    return ReferralStatusPayload(
      type: ReferralStatusType.success,
      title: 'تم قبول كود الإحالة بنجاح',
      message: 'تم التحقق من الكود بنجاح، وأصبحت الإحالة مرتبطة بحسابك.',
      referralCode: referralCode,
      representativeName: representativeName,
      autoDismissDuration:
          autoDismissDuration ?? const Duration(milliseconds: 3400),
    );
  }

  factory ReferralStatusPayload.error({
    String? referralCode,
    Duration? autoDismissDuration,
  }) {
    return ReferralStatusPayload(
      type: ReferralStatusType.error,
      title: 'كود الإحالة غير صحيح',
      message: 'يرجى التحقق من الكود والمحاولة مرة أخرى.',
      referralCode: referralCode,
      autoDismissDuration:
          autoDismissDuration ?? const Duration(milliseconds: 3400),
    );
  }

  factory ReferralStatusPayload.pending({
    String? referralCode,
    Duration? autoDismissDuration,
  }) {
    return ReferralStatusPayload(
      type: ReferralStatusType.pending,
      title: 'بانتظار التحقق من كود الإحالة',
      message:
          'تعذّر الاتصال مؤقتاً، سيتم التحقق من الكود تلقائياً عند توفر الإنترنت.',
      referralCode: referralCode,
      autoDismissDuration:
          autoDismissDuration ?? const Duration(milliseconds: 3600),
    );
  }

  factory ReferralStatusPayload.info({
    Duration? autoDismissDuration,
  }) {
    return ReferralStatusPayload(
      type: ReferralStatusType.info,
      title: 'رابط الدعوة بدون كود',
      message:
          'لم يتضمن الرابط كود إحالة صالحاً. يمكنك تصفح التطبيق مباشرة أو استخدام رابط دعوة مكتمل.',
      autoDismissDuration:
          autoDismissDuration ?? const Duration(milliseconds: 3200),
    );
  }

  factory ReferralStatusPayload.alreadyLinked({
    String? referralCode,
    String? representativeName,
    Duration? autoDismissDuration,
  }) {
    return ReferralStatusPayload(
      type: ReferralStatusType.info,
      title: 'كود الإحالة مسجّل مسبقاً',
      message:
          'تم التحقق من كود الإحالة وربطه بحسابك مسبقاً، ولا حاجة لإعادة التحقق.',
      referralCode: referralCode,
      representativeName: representativeName,
      autoDismissDuration:
          autoDismissDuration ?? const Duration(milliseconds: 3000),
    );
  }

  factory ReferralStatusPayload.loading({String? referralCode}) {
    return ReferralStatusPayload(
      type: ReferralStatusType.loading,
      title: 'جارٍ التحقق من كود الإحالة',
      message: 'يرجى الانتظار لحظة…',
      referralCode: referralCode,
    );
  }
}

/// Manages a single, deduplicated animated referral status overlay above the app.
///
/// Guarantees:
/// - Never stacks two referral overlays simultaneously.
/// - Deduplicates identical consecutive results within [_dedupeWindow].
/// - Cleans up safely if the underlying overlay/context is disposed.
class ReferralStatusOverlay {
  ReferralStatusOverlay._();

  static const Duration _dedupeWindow = Duration(milliseconds: 2500);

  static OverlayEntry? _activeEntry;
  static bool _activeEntryInserted = false;
  static GlobalKey<_ReferralStatusModalState>? _activeKey;
  static ReferralStatusType? _activeType;
  static String? _lastShownKey;
  static DateTime? _lastShownAt;

  /// Optional test hook invoked whenever a payload is accepted for display.
  @visibleForTesting
  static void Function(ReferralStatusPayload payload)? testObserver;

  /// Whether an overlay is currently visible.
  static bool get isShowing => _activeEntry != null;

  /// The type of the currently visible overlay, if any.
  static ReferralStatusType? get activeType => _activeType;

  /// Displays a referral status overlay using [overlayState] or [context].
  /// Returns `true` if displayed, `false` if deduplicated or no overlay exists.
  static bool show({
    required ReferralStatusPayload payload,
    BuildContext? context,
    OverlayState? overlayState,
  }) {
    final now = DateTime.now();
    if (payload.type != ReferralStatusType.loading &&
        _lastShownKey == payload.dedupeKey &&
        _lastShownAt != null &&
        now.difference(_lastShownAt!) < _dedupeWindow) {
      // Never leave a loading overlay stranded when a terminal result is deduplicated.
      if (_activeType == ReferralStatusType.loading) {
        _removeActiveImmediately();
      }
      return false;
    }

    final resolvedOverlay = overlayState ??
        (context != null && context.mounted
            ? Overlay.maybeOf(context, rootOverlay: true)
            : null);

    if (payload.type != ReferralStatusType.loading) {
      _lastShownKey = payload.dedupeKey;
      _lastShownAt = now;
    }

    testObserver?.call(payload);

    if (resolvedOverlay == null || !resolvedOverlay.mounted) {
      if (payload.type != ReferralStatusType.loading &&
          _activeType == ReferralStatusType.loading) {
        _removeActiveImmediately();
      }
      return false;
    }

    // Remove any existing referral overlay immediately before inserting the new one
    // so notifications never overlap or stack.
    _removeActiveImmediately();

    final modalKey = GlobalKey<_ReferralStatusModalState>();
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _ReferralStatusModal(
        key: modalKey,
        payload: payload,
        onFinishedExit: () {
          if (_activeEntry == entry) {
            _removeActiveImmediately();
          } else {
            try {
              entry.remove();
            } catch (_) {}
          }
        },
      ),
    );

    _activeEntry = entry;
    _activeEntryInserted = true;
    _activeKey = modalKey;
    _activeType = payload.type;
    resolvedOverlay.insert(entry);
    return true;
  }

  /// Dismisses the active overlay ONLY if it is currently a loading indicator.
  static void dismissIfLoading() {
    if (_activeType == ReferralStatusType.loading) {
      _removeActiveImmediately();
    }
  }

  /// Gracefully dismisses the currently visible overlay (if any).
  static void dismiss({bool immediate = false}) {
    if (immediate) {
      _removeActiveImmediately();
      return;
    }
    final state = _activeKey?.currentState;
    if (state != null && state.mounted) {
      state.triggerDismiss();
    } else {
      _removeActiveImmediately();
    }
  }

  static void _removeActiveImmediately() {
    final entry = _activeEntry;
    final wasInserted = _activeEntryInserted;
    _activeEntry = null;
    _activeEntryInserted = false;
    _activeKey = null;
    _activeType = null;
    if (entry != null && wasInserted) {
      try {
        entry.remove();
      } catch (_) {}
    }
  }

  /// Resets active overlay and deduplication state (safe for logout/testing).
  static void resetState() {
    _removeActiveImmediately();
    _lastShownKey = null;
    _lastShownAt = null;
    testObserver = null;
  }

  @visibleForTesting
  static void resetForTesting() => resetState();
}

class _ReferralStatusModal extends StatefulWidget {
  const _ReferralStatusModal({
    super.key,
    required this.payload,
    required this.onFinishedExit,
  });

  final ReferralStatusPayload payload;
  final VoidCallback onFinishedExit;

  @override
  State<_ReferralStatusModal> createState() => _ReferralStatusModalState();
}

class _ReferralStatusModalState extends State<_ReferralStatusModal>
    with TickerProviderStateMixin {
  static const Color _brandNavy = Color(0xFF0F172A);
  static const Color _brandGold = Color(0xFFC5A16B);
  static const Color _brandPearl = Color(0xFFF8FAFC);

  late final AnimationController _entryController;
  late final AnimationController _iconController;
  late final Animation<double> _backdropFade;
  late final Animation<double> _cardFade;
  late final Animation<double> _cardScale;
  late final Animation<double> _iconProgress;

  Timer? _autoDismissTimer;
  Timer? _iconDelayTimer;
  bool _isDismissing = false;
  bool _animationsStarted = false;

  @override
  void initState() {
    super.initState();

    _entryController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
      reverseDuration: const Duration(milliseconds: 190),
    );

    _iconController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 460),
    );

    _backdropFade = CurvedAnimation(
      parent: _entryController,
      curve: Curves.easeOut,
      reverseCurve: Curves.easeIn,
    );

    _cardFade = CurvedAnimation(
      parent: _entryController,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );

    _cardScale = Tween<double>(begin: 0.90, end: 1.0).animate(
      CurvedAnimation(
        parent: _entryController,
        curve: Curves.easeOutBack,
        reverseCurve: Curves.easeInCubic,
      ),
    );

    _iconProgress = CurvedAnimation(
      parent: _iconController,
      curve: Curves.easeOutCubic,
    );

    final duration = widget.payload.autoDismissDuration;
    if (duration != null && widget.payload.type != ReferralStatusType.loading) {
      _autoDismissTimer = Timer(duration, triggerDismiss);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_animationsStarted) return;
    _animationsStarted = true;

    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion) {
      _entryController.value = 1.0;
      _iconController.value = 1.0;
    } else {
      _entryController.forward();
      _iconDelayTimer = Timer(const Duration(milliseconds: 90), () {
        if (mounted && !_isDismissing) {
          _iconController.forward();
        }
      });
    }
  }

  void triggerDismiss() {
    if (_isDismissing || !mounted) return;
    _isDismissing = true;
    _autoDismissTimer?.cancel();

    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion) {
      widget.onFinishedExit();
      return;
    }

    _entryController.reverse().whenComplete(() {
      if (mounted) {
        widget.onFinishedExit();
      }
    });
  }

  @override
  void dispose() {
    _autoDismissTimer?.cancel();
    _iconDelayTimer?.cancel();
    _entryController.dispose();
    _iconController.dispose();
    super.dispose();
  }

  Color _accentColor() {
    switch (widget.payload.type) {
      case ReferralStatusType.success:
        return const Color(0xFF16A34A);
      case ReferralStatusType.error:
        return const Color(0xFFDC2626);
      case ReferralStatusType.pending:
      case ReferralStatusType.info:
      case ReferralStatusType.loading:
        return _brandGold;
    }
  }

  Color _accentBrightColor() {
    switch (widget.payload.type) {
      case ReferralStatusType.success:
        return const Color(0xFF22C55E);
      case ReferralStatusType.error:
        return const Color(0xFFEF4444);
      case ReferralStatusType.pending:
      case ReferralStatusType.info:
      case ReferralStatusType.loading:
        return const Color(0xFFD9BA86);
    }
  }

  Widget _buildAnimatedGlyph(Color accent, Color accentBright) {
    final type = widget.payload.type;

    if (type == ReferralStatusType.loading) {
      return SizedBox(
        width: 72,
        height: 72,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: accent.withValues(alpha: 0.14),
            border: Border.all(color: accent.withValues(alpha: 0.45), width: 1.5),
          ),
          child: Center(
            child: SizedBox(
              width: 32,
              height: 32,
              child: CircularProgressIndicator(
                strokeWidth: 3.0,
                valueColor: AlwaysStoppedAnimation<Color>(accentBright),
              ),
            ),
          ),
        ),
      );
    }

    if (type == ReferralStatusType.pending || type == ReferralStatusType.info) {
      final iconData = type == ReferralStatusType.pending
          ? Icons.wifi_tethering_error_rounded
          : Icons.info_outline_rounded;
      return AnimatedBuilder(
        animation: _iconProgress,
        builder: (context, _) {
          final v = _iconProgress.value;
          return Transform.scale(
            scale: 0.8 + (0.2 * v),
            child: Opacity(
              opacity: v.clamp(0.0, 1.0),
              child: Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [accentBright, accent],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: accent.withValues(alpha: 0.30),
                      blurRadius: 22,
                      spreadRadius: 2,
                    ),
                  ],
                ),
                child: Icon(iconData, color: _brandNavy, size: 36),
              ),
            ),
          );
        },
      );
    }

    // Success checkmark or Error X with smooth radial glow + sequential path drawing
    return AnimatedBuilder(
      animation: _iconProgress,
      builder: (context, _) {
        final v = _iconProgress.value;
        final badgeScale = (0.85 + 0.15 * Curves.easeOutBack.transform(v))
            .clamp(0.85, 1.05);
        return Transform.scale(
          scale: badgeScale,
          child: Container(
            width: 76,
            height: 76,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [accentBright, accent],
              ),
              boxShadow: [
                BoxShadow(
                  color: accent.withValues(alpha: 0.34),
                  blurRadius: 24,
                  spreadRadius: 3,
                ),
              ],
            ),
            child: CustomPaint(
              key: ValueKey<String>('referral_glyph_${type.name}'),
              painter: _StatusGlyphPainter(
                isSuccess: type == ReferralStatusType.success,
                progress: v,
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = _accentColor();
    final accentBright = _accentBrightColor();

    final surfaceColor = isDark ? _brandNavy : _brandPearl;
    final titleColor = isDark ? _brandPearl : _brandNavy;
    final messageColor = isDark
        ? _brandPearl.withValues(alpha: 0.78)
        : _brandNavy.withValues(alpha: 0.74);
    final borderColor = accent.withValues(alpha: isDark ? 0.42 : 0.32);
    final backdropColor = Colors.black.withValues(alpha: isDark ? 0.50 : 0.32);

    final code = widget.payload.referralCode?.trim();
    final repName = widget.payload.representativeName?.trim();
    final canManualDismiss = widget.payload.type != ReferralStatusType.loading;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Material(
        type: MaterialType.transparency,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Soft dimmed backdrop
            FadeTransition(
              opacity: _backdropFade,
              child: GestureDetector(
                key: const Key('referral_status_backdrop'),
                behavior: HitTestBehavior.opaque,
                onTap: canManualDismiss ? triggerDismiss : null,
                child: ColoredBox(color: backdropColor),
              ),
            ),
            // Centered responsive animated card
            SafeArea(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 20,
                  ),
                  child: FadeTransition(
                    opacity: _cardFade,
                    child: ScaleTransition(
                      scale: _cardScale,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 344),
                        child: SingleChildScrollView(
                          child: Semantics(
                            liveRegion: true,
                            label:
                                '${widget.payload.title}. ${widget.payload.message}',
                            child: Container(
                              key: Key(
                                'referral_status_card_${widget.payload.type.name}',
                              ),
                              decoration: BoxDecoration(
                                color: surfaceColor,
                                borderRadius: BorderRadius.circular(24),
                                border: Border.all(
                                  color: borderColor,
                                  width: 1.4,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(
                                      alpha: isDark ? 0.45 : 0.16,
                                    ),
                                    blurRadius: 28,
                                    offset: const Offset(0, 14),
                                  ),
                                  BoxShadow(
                                    color: accent.withValues(
                                      alpha: isDark ? 0.16 : 0.10,
                                    ),
                                    blurRadius: 24,
                                    spreadRadius: 1,
                                  ),
                                ],
                              ),
                              padding: const EdgeInsets.fromLTRB(
                                22,
                                18,
                                22,
                                20,
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (canManualDismiss)
                                    Align(
                                      alignment: Alignment.topLeft,
                                      child: InkWell(
                                        key: const Key(
                                          'referral_status_close_btn',
                                        ),
                                        onTap: triggerDismiss,
                                        borderRadius: BorderRadius.circular(18),
                                        child: Padding(
                                          padding: const EdgeInsets.all(4),
                                          child: Icon(
                                            Icons.close_rounded,
                                            size: 20,
                                            color: messageColor,
                                          ),
                                        ),
                                      ),
                                    )
                                  else
                                    const SizedBox(height: 8),
                                  _buildAnimatedGlyph(accent, accentBright),
                                  const SizedBox(height: 18),
                                  Text(
                                    widget.payload.title,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 17,
                                      fontWeight: FontWeight.w800,
                                      height: 1.35,
                                      color: titleColor,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    widget.payload.message,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w500,
                                      height: 1.6,
                                      color: messageColor,
                                    ),
                                  ),
                                  if (widget.payload.type ==
                                          ReferralStatusType.success &&
                                      code != null &&
                                      code.isNotEmpty) ...[
                                    const SizedBox(height: 14),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 7,
                                      ),
                                      decoration: BoxDecoration(
                                        color: accent.withValues(
                                          alpha: isDark ? 0.16 : 0.10,
                                        ),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: accent.withValues(alpha: 0.30),
                                        ),
                                      ),
                                      child: Wrap(
                                        alignment: WrapAlignment.center,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        spacing: 8,
                                        runSpacing: 4,
                                        children: [
                                          Directionality(
                                            textDirection: TextDirection.ltr,
                                            child: Text(
                                              code,
                                              style: TextStyle(
                                                fontFamily: 'Cairo',
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w800,
                                                letterSpacing: 0.8,
                                                color: isDark
                                                    ? accentBright
                                                    : accent,
                                              ),
                                            ),
                                          ),
                                          if (repName != null &&
                                              repName.isNotEmpty)
                                            Text(
                                              '• $repName',
                                              style: TextStyle(
                                                fontFamily: 'Cairo',
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w700,
                                                color: titleColor,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ],
                                  if (canManualDismiss) ...[
                                    const SizedBox(height: 18),
                                    SizedBox(
                                      width: double.infinity,
                                      child: TextButton(
                                        key: const Key(
                                          'referral_status_ok_btn',
                                        ),
                                        onPressed: triggerDismiss,
                                        style: TextButton.styleFrom(
                                          backgroundColor: accent.withValues(
                                            alpha: isDark ? 0.18 : 0.11,
                                          ),
                                          foregroundColor:
                                              isDark ? _brandPearl : accent,
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 10,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(12),
                                          ),
                                        ),
                                        child: const Text(
                                          'حسناً',
                                          style: TextStyle(
                                            fontFamily: 'Cairo',
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusGlyphPainter extends CustomPainter {
  const _StatusGlyphPainter({
    required this.isSuccess,
    required this.progress,
  });

  final bool isSuccess;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0) return;

    final paint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    if (isSuccess) {
      final path = Path()
        ..moveTo(size.width * 0.27, size.height * 0.52)
        ..lineTo(size.width * 0.44, size.height * 0.68)
        ..lineTo(size.width * 0.74, size.height * 0.34);

      for (final ui.PathMetric metric in path.computeMetrics()) {
        final extract = metric.extractPath(
          0,
          metric.length * progress.clamp(0.0, 1.0),
        );
        canvas.drawPath(extract, paint);
      }
      return;
    }

    // Sequential two-stroke X animation
    final firstStrokeProgress = (progress * 2.0).clamp(0.0, 1.0);
    final secondStrokeProgress = ((progress - 0.5) * 2.0).clamp(0.0, 1.0);

    if (firstStrokeProgress > 0) {
      final p1 = Path()
        ..moveTo(size.width * 0.31, size.height * 0.31)
        ..lineTo(size.width * 0.69, size.height * 0.69);
      for (final ui.PathMetric metric in p1.computeMetrics()) {
        canvas.drawPath(
          metric.extractPath(0, metric.length * firstStrokeProgress),
          paint,
        );
      }
    }

    if (secondStrokeProgress > 0) {
      final p2 = Path()
        ..moveTo(size.width * 0.69, size.height * 0.31)
        ..lineTo(size.width * 0.31, size.height * 0.69);
      for (final ui.PathMetric metric in p2.computeMetrics()) {
        canvas.drawPath(
          metric.extractPath(0, metric.length * secondStrokeProgress),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _StatusGlyphPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.isSuccess != isSuccess;
  }
}
