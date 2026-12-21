import 'package:flutter/material.dart';
import '../models/representative_models.dart';

/// Adaptive WCAG-AA/AAA high-contrast palette for the Representatives System.
/// Guarantees crisp readability in BOTH Light Mode (Pearl #F8FAFC) and
/// Dark Mode (Navy #0F172A) — never white-on-pearl or dark-on-navy.
class RepPalette {
  final bool isDark;
  final Color scaffoldBg;
  final Color surface;
  final Color surfaceElevated;
  final Color border;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color goldAccent;
  final Color goldText; // High-contrast gold suitable for text on [surface]
  final Color goldSoftBg;
  final Color navy;
  final Color pearl;
  final Color inputFill;

  const RepPalette({
    required this.isDark,
    required this.scaffoldBg,
    required this.surface,
    required this.surfaceElevated,
    required this.border,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.goldAccent,
    required this.goldText,
    required this.goldSoftBg,
    required this.navy,
    required this.pearl,
    required this.inputFill,
  });

  factory RepPalette.of(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (isDark) {
      return const RepPalette(
        isDark: true,
        scaffoldBg: Color(0xFF0B1220),
        surface: Color(0xFF152033),
        surfaceElevated: Color(0xFF1E293B),
        border: Color(0xFF2D3B52),
        textPrimary: Color(0xFFF8FAFC),
        textSecondary: Color(0xFFCBD5E1),
        textMuted: Color(0xFF94A3B8),
        goldAccent: RepBrandColors.gold,
        goldText: Color(0xFFE5C896),
        goldSoftBg: Color(0x29C5A16B),
        navy: RepBrandColors.navy,
        pearl: RepBrandColors.pearl,
        inputFill: Color(0xFF0F172A),
      );
    }
    return const RepPalette(
      isDark: false,
      scaffoldBg: RepBrandColors.pearl,
      surface: Colors.white,
      surfaceElevated: Color(0xFFF1F5F9),
      border: Color(0xFFCBD5E1),
      textPrimary: RepBrandColors.navy,
      textSecondary: Color(0xFF334155),
      textMuted: Color(0xFF475569),
      goldAccent: RepBrandColors.gold,
      goldText: Color(0xFF7A561E), // > 5.5:1 contrast on white/pearl!
      goldSoftBg: Color(0x1FC5A16B),
      navy: RepBrandColors.navy,
      pearl: RepBrandColors.pearl,
      inputFill: Color(0xFFF8FAFC),
    );
  }

  /// High-contrast foreground color for status badges on light or dark surfaces.
  Color statusForeground(Color base) {
    if (isDark) {
      if (base == RepBrandColors.success) return const Color(0xFF4ADE80);
      if (base == RepBrandColors.warning) return const Color(0xFFFBBF24);
      if (base == RepBrandColors.danger) return const Color(0xFFF87171);
      if (base == RepBrandColors.info) return const Color(0xFF38BDF8);
      if (base == RepBrandColors.gold) return const Color(0xFFE5C896);
      return const Color(0xFFCBD5E1);
    }
    if (base == RepBrandColors.success) return const Color(0xFF15803D);
    if (base == RepBrandColors.warning) return const Color(0xFFB45309);
    if (base == RepBrandColors.danger) return const Color(0xFFB91C1C);
    if (base == RepBrandColors.info) return const Color(0xFF0369A1);
    if (base == RepBrandColors.gold) return const Color(0xFF7A561E);
    return const Color(0xFF334155);
  }

  InputDecoration inputDecoration({
    required String label,
    String? hint,
    IconData? prefixIcon,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      labelStyle: TextStyle(
        fontFamily: 'Cairo',
        color: textSecondary,
        fontWeight: FontWeight.w600,
      ),
      hintStyle: TextStyle(fontFamily: 'Cairo', color: textMuted, fontSize: 13),
      prefixIcon: prefixIcon != null
          ? Icon(prefixIcon, color: goldText, size: 20)
          : null,
      filled: true,
      fillColor: inputFill,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: goldAccent, width: 1.6),
      ),
    );
  }
}

/// Editorial header introducing every tab/screen with a clear title and purpose.
class RepSectionHeader extends StatelessWidget {
  final String title;
  final String subtitle;
  final Widget? trailing;

  const RepSectionHeader({
    super.key,
    required this.title,
    required this.subtitle,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final p = RepPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 4,
            height: 38,
            margin: const EdgeInsets.only(left: 10, top: 2),
            decoration: BoxDecoration(
              color: p.goldAccent,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 16.5,
                    fontWeight: FontWeight.bold,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12.5,
                    color: p.textSecondary,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
        ],
      ),
    );
  }
}

/// Navy editorial hero banner with crisp Pearl text and Gold accents.
class RepHeroCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  const RepHeroCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: RepBrandColors.navy,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: RepBrandColors.gold.withValues(alpha: 0.45),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.14),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: child,
    );
  }
}

/// Clean high-contrast surface card for lists, summaries, and forms.
class RepCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final VoidCallback? onTap;

  const RepCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.margin,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = RepPalette.of(context);
    final box = Container(
      margin: margin,
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: p.border),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: onTap != null
            ? InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(16),
                child: Padding(padding: padding, child: child),
              )
            : Padding(padding: padding, child: child),
      ),
    );
    return box;
  }
}

/// KPI metric tile with clear icon, bold numeric value, and legible label.
class RepKpiTile extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color accent;
  final String? caption;

  const RepKpiTile({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.accent,
    this.caption,
  });

  @override
  Widget build(BuildContext context) {
    final p = RepPalette.of(context);
    final fg = p.statusForeground(accent);
    return RepCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: p.isDark ? 0.2 : 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 18, color: fg),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: p.textSecondary,
                    height: 1.25,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 17,
              fontWeight: FontWeight.bold,
              color: p.textPrimary,
            ),
          ),
          if (caption != null) ...[
            const SizedBox(height: 2),
            Text(
              caption!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 10.5,
                color: p.textMuted,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// High-contrast status pill badge.
class RepStatusBadge extends StatelessWidget {
  final String label;
  final Color color;
  final IconData? icon;

  const RepStatusBadge({
    super.key,
    required this.label,
    required this.color,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final p = RepPalette.of(context);
    final fg = p.statusForeground(color);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: p.isDark ? 0.22 : 0.13),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: color.withValues(alpha: p.isDark ? 0.45 : 0.3),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: fg),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }
}

/// Professional empty state with clear guidance and optional primary CTA.
class RepEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String description;
  final String? actionLabel;
  final VoidCallback? onAction;

  const RepEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final p = RepPalette.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: RepCard(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 26),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: p.goldSoftBg,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 32, color: p.goldText),
              ),
              const SizedBox(height: 14),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 15.5,
                  fontWeight: FontWeight.bold,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                description,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 12.5,
                  color: p.textSecondary,
                  height: 1.45,
                ),
              ),
              if (actionLabel != null && onAction != null) ...[
                const SizedBox(height: 16),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: RepBrandColors.navy,
                    foregroundColor: RepBrandColors.pearl,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 11,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: onAction,
                  icon: const Icon(
                    Icons.add_circle_outline,
                    size: 18,
                    color: RepBrandColors.gold,
                  ),
                  label: Text(
                    actionLabel!,
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Branded error state with retry action.
class RepErrorState extends StatelessWidget {
  final String title;
  final String message;
  final VoidCallback? onRetry;

  const RepErrorState({
    super.key,
    this.title = 'تعذّر تحميل البيانات',
    required this.message,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final p = RepPalette.of(context);
    final errFg = p.statusForeground(RepBrandColors.danger);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: RepCard(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline_rounded, size: 36, color: errFg),
              const SizedBox(height: 10),
              Text(
                title,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 12,
                  color: p.textSecondary,
                ),
              ),
              if (onRetry != null) ...[
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  onPressed: onRetry,
                  icon: Icon(Icons.refresh, size: 18, color: p.textPrimary),
                  label: Text(
                    'إعادة المحاولة',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                      color: p.textPrimary,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Branded loading state.
class RepLoadingState extends StatelessWidget {
  final String label;
  const RepLoadingState({super.key, this.label = 'جارٍ تحميل البيانات...'});

  @override
  Widget build(BuildContext context) {
    final p = RepPalette.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(color: RepBrandColors.gold),
          const SizedBox(height: 12),
          Text(
            label,
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 13,
              color: p.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

/// Official approved commission tariff card (Office 5k, Chalet 7.5k, Farm 7.5k, Hall 10k).
class RepTariffCard extends StatelessWidget {
  final Map<String, int>? rates;
  const RepTariffCard({super.key, this.rates});

  @override
  Widget build(BuildContext context) {
    final p = RepPalette.of(context);
    final office = rates?['office'] ?? 5000;
    final chalet = rates?['chalet'] ?? 7500;
    final farm = rates?['farm'] ?? 7500;
    final hall = rates?['hall'] ?? 10000;
    final items = [
      ('مكتب عقاري', formatIqd(office), Icons.apartment_rounded),
      ('شاليه', formatIqd(chalet), Icons.villa_outlined),
      ('مزرعة', formatIqd(farm), Icons.park_outlined),
      ('قاعة مناسبات', formatIqd(hall), Icons.celebration_outlined),
    ];
    return RepCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.payments_outlined, color: p.goldText, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'تعرفة العمولات المعتمدة (تُستحق عند النشر الفعلي فقط)',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: p.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: items
                .map(
                  (it) => Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: p.surfaceElevated,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: p.border),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(it.$3, size: 15, color: p.goldText),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: '${it.$1}: ',
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 12,
                                    color: p.textSecondary,
                                  ),
                                ),
                                TextSpan(
                                  text: it.$2,
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: p.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                            softWrap: true,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
                .toList(),
          ),
        ],
      ),
    );
  }
}


/// Scoped theme wrapper for all Representatives screens, banners, dialogs,
/// and bottom sheets.
///
/// Overrides [AppTheme]'s global `ElevatedButtonTheme` (`minimumSize: Size(double.infinity, 58)`)
/// which otherwise throws `BoxConstraints forces an infinite width` whenever an
/// [ElevatedButton] is rendered inside a [Row], [Wrap], or [AlertDialog.actions].
class RepThemeScope extends StatelessWidget {
  final Widget child;

  const RepThemeScope({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context);
    final p = RepPalette.of(context);
    return Theme(
      data: base.copyWith(
        appBarTheme: base.appBarTheme.copyWith(
          backgroundColor: RepBrandColors.navy,
          foregroundColor: RepBrandColors.pearl,
          iconTheme: const IconThemeData(color: RepBrandColors.pearl),
          actionsIconTheme: const IconThemeData(color: RepBrandColors.pearl),
          titleTextStyle: const TextStyle(
            fontFamily: 'Cairo',
            fontWeight: FontWeight.bold,
            fontSize: 16,
            color: RepBrandColors.pearl,
          ),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            minimumSize: const Size(0, 44),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 44),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            minimumSize: const Size(0, 40),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          ),
        ),
        dialogTheme: base.dialogTheme.copyWith(
          backgroundColor: p.surface,
          titleTextStyle: TextStyle(
            fontFamily: 'Cairo',
            fontWeight: FontWeight.bold,
            fontSize: 16,
            color: p.textPrimary,
          ),
          contentTextStyle: TextStyle(
            fontFamily: 'Cairo',
            fontSize: 13.5,
            color: p.textSecondary,
          ),
        ),
      ),
      child: child,
    );
  }
}

class RepControllersScope extends StatefulWidget {
  const RepControllersScope({
    super.key,
    required this.controllers,
    required this.builder,
  });

  final List<ChangeNotifier> controllers;
  final WidgetBuilder builder;

  @override
  State<RepControllersScope> createState() => _RepControllersScopeState();
}

class _RepControllersScopeState extends State<RepControllersScope> {
  @override
  void dispose() {
    for (final c in widget.controllers) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}

Future<T?> showRepDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  List<ChangeNotifier> controllers = const [],
}) {
  return showDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    builder: (ctx) => RepThemeScope(
      child: controllers.isEmpty
          ? builder(ctx)
          : RepControllersScope(controllers: controllers, builder: builder),
    ),
  );
}

Future<T?> showRepModalBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = false,
  Color? backgroundColor,
  ShapeBorder? shape,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    backgroundColor: backgroundColor,
    shape: shape,
    builder: (ctx) => RepThemeScope(child: builder(ctx)),
  );
}
