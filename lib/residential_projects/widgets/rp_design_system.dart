import 'package:flutter/material.dart';
import '../models/rp_models.dart';
import 'rp_crystal_theme.dart';

/// Shared bottom-safe wrapper for all Residential Projects screens, forms, and sheets.
/// Keeps Edge-to-Edge AppBar while guaranteeing bottom Save/Submit buttons NEVER sit
/// behind the Android System Navigation Bar or software keyboard.
class RpSafeBody extends StatelessWidget {
  const RpSafeBody({
    super.key,
    required this.child,
    this.top = false,
  });

  final Widget child;
  final bool top;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: top,
      bottom: true,
      child: child,
    );
  }
}

/// Computes safe scroll padding so the last button in long forms/lists always scrolls
/// completely above the Android System Navigation Bar.
EdgeInsets rpSafeScrollPadding(
  BuildContext context, {
  double horizontal = 14,
  double top = 14,
  double bottom = 28,
}) {
  final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
  return EdgeInsets.fromLTRB(horizontal, top, horizontal, bottom + bottomInset);
}

/// Unified G129 Design System for Residential Projects.
/// Enforces Navy (#0F172A), Gold (#C5A16B), Pearl (#F8FAFC),
/// Tajawal typography, RTL directionality, monochrome gray icons,
/// and consistent InputDecoration / Buttons / Cards / States.
class RpDesignSystem {
  static ThemeData theme(BuildContext context) {
    final base = Theme.of(context);
    final isDark = base.brightness == Brightness.dark;
    final baseTextTheme = base.textTheme.apply(fontFamily: 'Cairo');
    final onSurface = isDark ? RpPalette.pearl : RpPalette.navy;
    final scaffoldBg = isDark ? RpPalette.navy : RpPalette.pearl;

    return base.copyWith(
      scaffoldBackgroundColor: scaffoldBg,
      colorScheme: base.colorScheme.copyWith(
        primary: RpPalette.gold,
        onPrimary: RpPalette.navy,
      ),
      textTheme: baseTextTheme.apply(
        bodyColor: onSurface,
        displayColor: onSurface,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          minimumSize: const Size(0, 42),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 42),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      appBarTheme: base.appBarTheme.copyWith(
        backgroundColor: isDark ? RpPalette.navy : Colors.white,
        foregroundColor: onSurface,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 17,
          fontWeight: FontWeight.w700,
          color: onSurface,
        ),
        iconTheme: IconThemeData(
          color: RpPalette.iconColor(context),
          size: 22,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark
            ? Colors.white.withValues(alpha: 0.05)
            : RpPalette.pearl,
        isDense: false,
        floatingLabelBehavior: FloatingLabelBehavior.always,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        labelStyle: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: isDark ? RpPalette.iconDark : RpPalette.iconLight,
        ),
        floatingLabelStyle: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: isDark ? RpPalette.gold : RpPalette.navy,
        ),
        hintStyle: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 13,
          color: (isDark ? RpPalette.iconDark : RpPalette.iconLight)
              .withValues(alpha: 0.78),
        ),
        errorStyle: const TextStyle(
          fontFamily: 'Cairo',
          fontSize: 12,
          color: Colors.redAccent,
        ),
        errorMaxLines: 2,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(
            color: isDark
                ? Colors.white.withValues(alpha: 0.16)
                : RpPalette.iconLight.withValues(alpha: 0.25),
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(
            color: isDark
                ? Colors.white.withValues(alpha: 0.16)
                : RpPalette.iconLight.withValues(alpha: 0.25),
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: RpPalette.gold, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Colors.redAccent, width: 1.2),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Colors.redAccent, width: 1.5),
        ),
      ),
    );
  }

  static TextStyle fieldTextStyle(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return TextStyle(
      fontFamily: 'Cairo',
      fontSize: 14,
      height: 1.45,
      fontWeight: FontWeight.w500,
      color: isDark ? RpPalette.pearl : RpPalette.navy,
    );
  }

  static InputDecoration inputDecoration(
    BuildContext context, {
    required String label,
    String? hint,
    IconData? prefixIcon,
    Widget? suffixIcon,
    bool multiline = false,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final icColor = RpPalette.iconColor(context);
    return InputDecoration(
      labelText: label,
      hintText: hint,
      alignLabelWithHint: multiline,
      isDense: false,
      floatingLabelBehavior: FloatingLabelBehavior.always,
      filled: true,
      fillColor: isDark
          ? Colors.white.withValues(alpha: 0.05)
          : RpPalette.pearl,
      contentPadding: EdgeInsets.symmetric(
        horizontal: 14,
        vertical: multiline ? 14 : 13,
      ),
      prefixIcon: prefixIcon != null
          ? Icon(prefixIcon, size: 19, color: icColor)
          : null,
      suffixIcon: suffixIcon,
      errorMaxLines: 2,
      labelStyle: TextStyle(
        fontFamily: 'Cairo',
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: icColor,
      ),
      floatingLabelStyle: TextStyle(
        fontFamily: 'Cairo',
        fontSize: 13,
        fontWeight: FontWeight.w700,
        color: isDark ? RpPalette.gold : RpPalette.navy,
      ),
      hintStyle: TextStyle(
        fontFamily: 'Cairo',
        fontSize: 13,
        color: icColor.withValues(alpha: 0.72),
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(
          color: isDark
              ? Colors.white.withValues(alpha: 0.16)
              : RpPalette.iconLight.withValues(alpha: 0.25),
        ),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(
          color: isDark
              ? Colors.white.withValues(alpha: 0.16)
              : RpPalette.iconLight.withValues(alpha: 0.25),
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: RpPalette.gold, width: 1.5),
      ),
    );
  }
}

/// Direction-aware RTL/LTR Back Button (minimum 44x44 touch target).
/// Uses `Icons.arrow_back_rounded` (`matchTextDirection: true`) so in RTL
/// it points cleanly to the right (->) without manual flipping bugs.
class RpBackButton extends StatelessWidget {
  const RpBackButton({
    super.key,
    this.onPressed,
    this.frosted = false,
    this.tooltip = 'رجوع',
  });

  final VoidCallback? onPressed;
  final bool frosted;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final action = onPressed ?? () => Navigator.of(context).maybePop();
    if (frosted) {
      return IconButton(
        tooltip: tooltip,
        onPressed: action,
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        icon: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: (isDark ? RpPalette.navy : Colors.white)
                .withValues(alpha: 0.88),
            shape: BoxShape.circle,
            border: Border.all(
              color: (isDark ? Colors.white : RpPalette.navy)
                  .withValues(alpha: 0.12),
            ),
          ),
          alignment: Alignment.center,
          child: Icon(
            Icons.arrow_back_rounded,
            size: 20,
            color: isDark ? RpPalette.pearl : RpPalette.navy,
          ),
        ),
      );
    }
    return IconButton(
      tooltip: tooltip,
      onPressed: action,
      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
      icon: Icon(
        Icons.arrow_back_rounded,
        size: 22,
        color: RpPalette.iconColor(context),
      ),
    );
  }
}

/// G143: Visible directional chevrons are removed across Residential Complexes UI.
class RpTrailingChevron extends StatelessWidget {
  const RpTrailingChevron({super.key, this.size = 20});

  final double size;

  @override
  Widget build(BuildContext context) {
    return const SizedBox.shrink();
  }
}

class RpPrimaryButton extends StatelessWidget {
  const RpPrimaryButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.isLoading = false,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return ElevatedButton(
      style: ElevatedButton.styleFrom(
        backgroundColor: RpPalette.gold,
        foregroundColor: RpPalette.navy,
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        elevation: 0,
      ),
      onPressed: isLoading ? null : onPressed,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (isLoading) ...[
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 8),
          ] else if (icon != null) ...[
            Icon(icon, size: 18, color: RpPalette.navy),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Text(
              label,
              textAlign: TextAlign.center,
              softWrap: true,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 14,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class RpSectionCard extends StatelessWidget {
  const RpSectionCard({
    super.key,
    required this.title,
    required this.icon,
    required this.child,
    this.subtitle,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final IconData icon;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF111C33) : Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.12)
              : RpPalette.iconLight.withValues(alpha: 0.18),
        ),
        boxShadow: [
          BoxShadow(
            color: RpPalette.navy.withValues(alpha: isDark ? 0.22 : 0.05),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              RpCrystalIcon(icon: icon, boxSize: 38, size: 19),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: isDark ? RpPalette.pearl : RpPalette.navy,
                      ),
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        style: TextStyle(
                          fontSize: 12,
                          color: RpPalette.iconColor(context),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

class RpEmptyState extends StatelessWidget {
  const RpEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            RpCrystalIcon(icon: icon, boxSize: 56, size: 26),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: isDark ? RpPalette.pearl : RpPalette.navy,
              ),
            ),
            if (subtitle != null && subtitle!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                subtitle!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: RpPalette.iconColor(context),
                ),
              ),
            ],
            if (action != null) ...[
              const SizedBox(height: 14),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}
