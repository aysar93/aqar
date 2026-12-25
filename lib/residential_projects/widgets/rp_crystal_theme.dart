import 'dart:ui';
import 'package:flutter/material.dart';
import '../models/rp_models.dart';

/// Crystal Glass / Frosted Glass / Transparent Glassmorphism icon container
/// for the Residential Complexes system.
/// Keeps icons in elegant neutral gray by default while supporting active
/// Navy/Gold identity accents when highlighted.
class RpCrystalIcon extends StatelessWidget {
  const RpCrystalIcon({
    super.key,
    required this.icon,
    this.size = RpPalette.iconSize,
    this.boxSize = 40,
    this.borderRadius = 12,
    this.isActive = false,
    this.onDarkBackground = false,
    this.padding,
  });

  final IconData icon;
  final double size;
  final double boxSize;
  final double borderRadius;
  final bool isActive;
  final bool onDarkBackground;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark || onDarkBackground;
    final iconColor = isActive
        ? (isDark ? RpPalette.gold : RpPalette.navy)
        : (onDarkBackground ? RpPalette.iconOnDark : RpPalette.iconColor(context));

    final bgGradient = isActive
        ? [
            RpPalette.gold.withValues(alpha: isDark ? 0.24 : 0.20),
            RpPalette.gold.withValues(alpha: isDark ? 0.08 : 0.06),
          ]
        : isDark
            ? [
                Colors.white.withValues(alpha: 0.14),
                Colors.white.withValues(alpha: 0.05),
              ]
            : [
                Colors.white.withValues(alpha: 0.78),
                RpPalette.pearl.withValues(alpha: 0.45),
              ];

    final borderColor = isActive
        ? RpPalette.gold.withValues(alpha: 0.55)
        : (isDark
            ? Colors.white.withValues(alpha: 0.18)
            : RpPalette.iconLight.withValues(alpha: 0.22));

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
        child: Container(
          width: boxSize,
          height: boxSize,
          padding: padding,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: bgGradient,
            ),
            borderRadius: BorderRadius.circular(borderRadius),
            border: Border.all(color: borderColor, width: 1),
            boxShadow: [
              BoxShadow(
                color: RpPalette.navy.withValues(alpha: isDark ? 0.22 : 0.06),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: size, color: iconColor),
        ),
      ),
    );
  }
}

/// Frosted glass pill badge for overlays (Map, Media Count, Status).
class RpCrystalBadge extends StatelessWidget {
  const RpCrystalBadge({
    super.key,
    required this.label,
    this.icon,
    this.onTap,
    this.isHighlighted = false,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool isHighlighted;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isHighlighted
        ? (isDark ? RpPalette.gold : RpPalette.navy)
        : (isDark ? Colors.white : RpPalette.navy);
    final iconColor = isHighlighted
        ? RpPalette.navy
        : RpPalette.iconColor(context);

    final child = ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: isHighlighted
                ? RpPalette.gold.withValues(alpha: 0.92)
                : (isDark
                    ? RpPalette.navy.withValues(alpha: 0.72)
                    : Colors.white.withValues(alpha: 0.86)),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isHighlighted
                  ? RpPalette.gold
                  : Colors.white.withValues(alpha: isDark ? 0.22 : 0.65),
            ),
            boxShadow: [
              BoxShadow(
                color: RpPalette.navy.withValues(alpha: 0.10),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 16, color: iconColor),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: isHighlighted ? RpPalette.navy : fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (onTap == null) return child;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: child,
      ),
    );
  }
}

class RpAmenityItem {
  final String name;
  final IconData icon;

  const RpAmenityItem(this.name, this.icon);
}

/// Standard Arabic amenities catalog for Residential Complexes (zero emojis).
class RpAmenityCatalog {
  static const List<RpAmenityItem> presets = [
    RpAmenityItem('صالة رياضية للنساء', Icons.fitness_center_outlined),
    RpAmenityItem('صالة رياضية للرجال', Icons.sports_gymnastics_outlined),
    RpAmenityItem('مسبح', Icons.pool_outlined),
    RpAmenityItem('مسبح نسائي', Icons.water_outlined),
    RpAmenityItem('حديقة', Icons.park_outlined),
    RpAmenityItem('ألعاب أطفال', Icons.toys_outlined),
    RpAmenityItem('حضانة', Icons.child_care_outlined),
    RpAmenityItem('مدرسة', Icons.school_outlined),
    RpAmenityItem('مركز صحي', Icons.local_hospital_outlined),
    RpAmenityItem('صيدلية', Icons.local_pharmacy_outlined),
    RpAmenityItem('جامع', Icons.mosque_outlined),
    RpAmenityItem('مصلى', Icons.auto_awesome_mosaic_outlined),
    RpAmenityItem('مركز صيانة', Icons.build_outlined),
    RpAmenityItem('صالون نسائي', Icons.content_cut_outlined),
    RpAmenityItem('صالون رجالي', Icons.face_retouching_natural_outlined),
    RpAmenityItem('استعلامات', Icons.support_agent_outlined),
    RpAmenityItem('أمن وحراسة', Icons.security_outlined),
    RpAmenityItem('كاميرات مراقبة', Icons.videocam_outlined),
    RpAmenityItem('مواقف سيارات', Icons.local_parking_outlined),
    RpAmenityItem('مصاعد', Icons.elevator_outlined),
    RpAmenityItem('مول تجاري', Icons.storefront_outlined),
    RpAmenityItem('مطاعم', Icons.restaurant_outlined),
    RpAmenityItem('مقاهٍ', Icons.local_cafe_outlined),
    RpAmenityItem('مساحات خضراء', Icons.eco_outlined),
    RpAmenityItem('مسارات للمشي', Icons.directions_walk_outlined),
    RpAmenityItem('مناطق ترفيه', Icons.celebration_outlined),
    RpAmenityItem('خدمات تنظيف', Icons.cleaning_services_outlined),
    RpAmenityItem('خدمة إنترنت', Icons.wifi_outlined),
    RpAmenityItem('كهرباء مستقرة', Icons.bolt_outlined),
  ];

  static const List<IconData> customIconChoices = [
    Icons.verified_outlined,
    Icons.apartment_outlined,
    Icons.local_convenience_store_outlined,
    Icons.ev_station_outlined,
    Icons.solar_power_outlined,
    Icons.water_drop_outlined,
    Icons.local_laundry_service_outlined,
    Icons.meeting_room_outlined,
  ];

  static IconData iconFor(String label) {
    final trimmed = label.trim();
    for (final p in presets) {
      if (p.name == trimmed) return p.icon;
    }
    final lower = trimmed.toLowerCase();
    if (lower.contains('أمن') || lower.contains('حراسة')) {
      return Icons.security_outlined;
    }
    if (lower.contains('كاميرا') || lower.contains('مراقب')) {
      return Icons.videocam_outlined;
    }
    if (lower.contains('مسبح')) return Icons.pool_outlined;
    if (lower.contains('رياض') || lower.contains('جيم')) {
      return Icons.fitness_center_outlined;
    }
    if (lower.contains('حديقة') || lower.contains('خضراء')) {
      return Icons.park_outlined;
    }
    if (lower.contains('مدرسة')) return Icons.school_outlined;
    if (lower.contains('حضانة') || lower.contains('أطفال')) {
      return Icons.child_care_outlined;
    }
    if (lower.contains('صحي') || lower.contains('عيادة')) {
      return Icons.local_hospital_outlined;
    }
    if (lower.contains('صيدلية')) return Icons.local_pharmacy_outlined;
    if (lower.contains('جامع') || lower.contains('مسجد') || lower.contains('مصلى')) {
      return Icons.mosque_outlined;
    }
    if (lower.contains('موقف') || lower.contains('كراج')) {
      return Icons.local_parking_outlined;
    }
    if (lower.contains('مصعد')) return Icons.elevator_outlined;
    if (lower.contains('كهرباء') || lower.contains('مولد') || lower.contains('طاقة')) {
      return Icons.bolt_outlined;
    }
    if (lower.contains('مول') || lower.contains('تجاري')) {
      return Icons.storefront_outlined;
    }
    if (lower.contains('مطعم')) return Icons.restaurant_outlined;
    if (lower.contains('مقهى') || lower.contains('كافيه')) {
      return Icons.local_cafe_outlined;
    }
    if (lower.contains('إنترنت') || lower.contains('نت')) {
      return Icons.wifi_outlined;
    }
    if (lower.contains('صيانة')) return Icons.build_outlined;
    return Icons.check_circle_outline;
  }
}
