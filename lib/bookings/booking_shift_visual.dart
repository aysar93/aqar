import 'package:flutter/material.dart';

/// Canonical period categories used across chalets, farms, halls, and bookings.
enum BookingShiftKind { morning, evening, night, fullDay, other }

/// Unified visual specification for booking periods (morning, evening, night, full day)
/// shared between Android and iOS in both light and dark modes.
class BookingShiftVisual {
  const BookingShiftVisual({
    required this.kind,
    required this.label,
    required this.icon,
    required this.lightForeground,
    required this.darkForeground,
    required this.lightBackground,
    required this.darkBackground,
    required this.lightBorder,
    required this.darkBorder,
    required this.accentColor,
  });

  final BookingShiftKind kind;
  final String label;
  final IconData icon;
  final Color lightForeground;
  final Color darkForeground;
  final Color lightBackground;
  final Color darkBackground;
  final Color lightBorder;
  final Color darkBorder;
  final Color accentColor;

  Color foreground(Brightness brightness) =>
      brightness == Brightness.dark ? darkForeground : lightForeground;

  Color background(Brightness brightness) =>
      brightness == Brightness.dark ? darkBackground : lightBackground;

  Color border(Brightness brightness) =>
      brightness == Brightness.dark ? darkBorder : lightBorder;

  /// Canonical storage key for a shift kind.
  static String kindKey(BookingShiftKind kind) => switch (kind) {
        BookingShiftKind.morning => 'morning',
        BookingShiftKind.evening => 'evening',
        BookingShiftKind.night => 'night',
        BookingShiftKind.fullDay => 'full_day',
        BookingShiftKind.other => 'other',
      };

  /// Compact badge label for a shift kind.
  static String shortLabelForKind(BookingShiftKind kind, {String? fallback}) =>
      switch (kind) {
        BookingShiftKind.morning => 'صباحي',
        BookingShiftKind.evening => 'مسائي',
        BookingShiftKind.night => 'ليلي',
        BookingShiftKind.fullDay => 'يوم كامل',
        BookingShiftKind.other =>
          (fallback ?? '').replaceAll('الفترة', '').trim().isNotEmpty
              ? (fallback ?? '').replaceAll('الفترة', '').trim()
              : (fallback ?? 'فترة مخصصة'),
      };

  /// Sort order for displaying shift badges consistently.
  static int sortOrderForKind(BookingShiftKind kind) => switch (kind) {
        BookingShiftKind.morning => 0,
        BookingShiftKind.evening => 1,
        BookingShiftKind.night => 2,
        BookingShiftKind.fullDay => 3,
        BookingShiftKind.other => 4,
      };

  // الصباحية: شروق الشمس / شمس الصباح
  static const _morningSpec = BookingShiftVisual(
    kind: BookingShiftKind.morning,
    label: 'صباحي',
    icon: Icons.wb_sunny_rounded,
    lightForeground: Color(0xFFB45309),
    darkForeground: Color(0xFFFBBF24),
    lightBackground: Color(0xFFFEF3C7),
    darkBackground: Color(0x33F59E0B),
    lightBorder: Color(0x66D97706),
    darkBorder: Color(0x80FBBF24),
    accentColor: Color(0xFFD97706),
  );

  // المسائية: غروب الشمس / الأفق المسائي
  static const _eveningSpec = BookingShiftVisual(
    kind: BookingShiftKind.evening,
    label: 'مسائي',
    icon: Icons.wb_twilight_rounded,
    lightForeground: Color(0xFFC2410C),
    darkForeground: Color(0xFFFB923C),
    lightBackground: Color(0xFFFFEDD5),
    darkBackground: Color(0x33F97316),
    lightBorder: Color(0x66EA580C),
    darkBorder: Color(0x80FB923C),
    accentColor: Color(0xFFEA580C),
  );

  // الليلية: القمر والنجوم
  static const _nightSpec = BookingShiftVisual(
    kind: BookingShiftKind.night,
    label: 'ليلي',
    icon: Icons.nights_stay_rounded,
    lightForeground: Color(0xFF3730A3),
    darkForeground: Color(0xFF93C5FD),
    lightBackground: Color(0xFFE0E7FF),
    darkBackground: Color(0x333B82F6),
    lightBorder: Color(0x664F46E5),
    darkBorder: Color(0x8093C5FD),
    accentColor: Color(0xFF4F46E5),
  );

  // اليوم الكامل
  static const _fullDaySpec = BookingShiftVisual(
    kind: BookingShiftKind.fullDay,
    label: 'يوم كامل',
    icon: Icons.timelapse_rounded,
    lightForeground: Color(0xFF047857),
    darkForeground: Color(0xFF34D399),
    lightBackground: Color(0xFFD1FAE5),
    darkBackground: Color(0x3310B981),
    lightBorder: Color(0x66059669),
    darkBorder: Color(0x8034D399),
    accentColor: Color(0xFF059669),
  );

  static const _otherSpec = BookingShiftVisual(
    kind: BookingShiftKind.other,
    label: 'فترة مخصصة',
    icon: Icons.schedule_rounded,
    lightForeground: Color(0xFF334155),
    darkForeground: Color(0xFFE2E8F0),
    lightBackground: Color(0xFFF1F5F9),
    darkBackground: Color(0x3364748B),
    lightBorder: Color(0x6664748B),
    darkBorder: Color(0x8094A3B8),
    accentColor: Color(0xFFC5A16B),
  );

  static BookingShiftVisual specForKind(BookingShiftKind kind, {String? label}) {
    final base = switch (kind) {
      BookingShiftKind.morning => _morningSpec,
      BookingShiftKind.evening => _eveningSpec,
      BookingShiftKind.night => _nightSpec,
      BookingShiftKind.fullDay => _fullDaySpec,
      BookingShiftKind.other => _otherSpec,
    };
    final trimmed = label?.trim() ?? '';
    if (trimmed.isEmpty) return base;
    return BookingShiftVisual(
      kind: base.kind,
      label: trimmed,
      icon: base.icon,
      lightForeground: base.lightForeground,
      darkForeground: base.darkForeground,
      lightBackground: base.lightBackground,
      darkBackground: base.darkBackground,
      lightBorder: base.lightBorder,
      darkBorder: base.darkBorder,
      accentColor: base.accentColor,
    );
  }

  static BookingShiftKind? _classifyStructuredToken(String? raw) {
    final token = (raw ?? '').trim().toLowerCase();
    if (token.isEmpty) return null;
    if (token == 'full_day' ||
        token == 'fullday' ||
        token == '24h' ||
        token == 'shift_fullday' ||
        token == 'shift_full_day' ||
        token.startsWith('shift_fullday_') ||
        token.startsWith('shift_full_day_')) {
      return BookingShiftKind.fullDay;
    }
    if (token == 'morning' ||
        token == 'am' ||
        token == 'shift_morning' ||
        token.startsWith('shift_morning_')) {
      return BookingShiftKind.morning;
    }
    if (token == 'evening' ||
        token == 'pm' ||
        token == 'shift_evening' ||
        token.startsWith('shift_evening_')) {
      return BookingShiftKind.evening;
    }
    if (token == 'night' ||
        token == 'overnight' ||
        token == 'shift_night' ||
        token.startsWith('shift_night_')) {
      return BookingShiftKind.night;
    }
    return null;
  }

  /// Classifies a shift reliably from structured keys (`kind` / `id` prefix) first,
  /// then human-readable `name`, then alphabetic `id` keywords (never numeric
  /// timestamp digits), and finally Baghdad local check-in/out minutes.
  static BookingShiftKind classify({
    String? kind,
    String? id,
    String? name,
    int? checkInMinute,
    int? checkOutMinute,
  }) {
    final byKind = _classifyStructuredToken(kind);
    if (byKind != null) return byKind;

    final byId = _classifyStructuredToken(id);
    if (byId != null) return byId;

    final nameText = (name ?? '').trim().toLowerCase();
    if (nameText.isNotEmpty) {
      if (nameText.contains('كامل') ||
          nameText.contains('يوم كامل') ||
          nameText.contains('24 ساعة') ||
          nameText.contains('24 ساعه') ||
          RegExp(r'(^|[^0-9])24h?($|[^0-9])').hasMatch(nameText) ||
          nameText.contains('fullday') ||
          nameText.contains('full_day') ||
          nameText.contains('full day')) {
        return BookingShiftKind.fullDay;
      }
      if (nameText.contains('ليل') ||
          nameText.contains('ليلي') ||
          nameText.contains('مبيت') ||
          nameText.contains('night') ||
          nameText.contains('overnight')) {
        return BookingShiftKind.night;
      }
      if (nameText.contains('مساء') ||
          nameText.contains('مسائ') ||
          nameText.contains('عصر') ||
          nameText.contains('غروب') ||
          nameText.contains('evening')) {
        return BookingShiftKind.evening;
      }
      if (nameText.contains('صباح') ||
          nameText.contains('صبح') ||
          nameText.contains('نهار') ||
          nameText.contains('شروق') ||
          nameText.contains('morning')) {
        return BookingShiftKind.morning;
      }
    }

    // Check alphabetic segments of id/kind only — never match numeric timestamps
    // (e.g. shift_morning_1795817158244224 contains '24' in its timestamp).
    final alphaId =
        '${id ?? ''} ${kind ?? ''}'.toLowerCase().replaceAll(RegExp(r'[0-9]+'), ' ');
    if (alphaId.contains('fullday') || alphaId.contains('full_day')) {
      return BookingShiftKind.fullDay;
    }
    if (alphaId.contains('night') || alphaId.contains('overnight')) {
      return BookingShiftKind.night;
    }
    if (alphaId.contains('evening')) {
      return BookingShiftKind.evening;
    }
    if (alphaId.contains('morning')) {
      return BookingShiftKind.morning;
    }

    if (checkInMinute != null) {
      if (checkOutMinute != null) {
        final duration = ((checkOutMinute - checkInMinute) + 1440) % 1440;
        if (duration == 0 || duration >= 1200) {
          return BookingShiftKind.fullDay;
        }
      }
      if (checkInMinute >= 1200 || checkInMinute < 240) {
        return BookingShiftKind.night;
      }
      if (checkInMinute >= 720) {
        return BookingShiftKind.evening;
      }
      return BookingShiftKind.morning;
    }
    return BookingShiftKind.other;
  }

  /// Resolves visual configuration from either a shift/pricing Map or a String.
  static BookingShiftVisual resolve(
    dynamic shiftOrPricing, {
    String? fallbackLabel,
  }) {
    if (shiftOrPricing is Map) {
      final kindStr = shiftOrPricing['kind']?.toString();
      final idStr = shiftOrPricing['id']?.toString();
      final nameStr = shiftOrPricing['name']?.toString();
      final modeStr = shiftOrPricing['mode']?.toString();
      final startRaw = shiftOrPricing['checkInMinute'] ?? shiftOrPricing['startMinute'];
      final endRaw = shiftOrPricing['checkOutMinute'] ?? shiftOrPricing['endMinute'];
      final kind = classify(
        kind: kindStr,
        id: idStr,
        name: nameStr ?? (modeStr == 'shifts' ? null : modeStr),
        checkInMinute: startRaw is num ? startRaw.toInt() : null,
        checkOutMinute: endRaw is num ? endRaw.toInt() : null,
      );
      final displayName = (nameStr != null && nameStr.trim().isNotEmpty)
          ? nameStr.trim()
          : (fallbackLabel ?? '');
      return specForKind(kind, label: displayName.isNotEmpty ? displayName : null);
    }
    final text = shiftOrPricing?.toString().trim() ?? '';
    final kind = classify(name: text);
    return specForKind(
      kind,
      label: text.isNotEmpty ? text : fallbackLabel,
    );
  }
}

/// Accessible pill badge for booking shift periods with distinct morning/evening
/// icons and contrast-safe colors across light and dark modes.
class BookingPeriodBadge extends StatelessWidget {
  const BookingPeriodBadge({
    super.key,
    required this.shift,
    this.compact = false,
    this.iconOnly = false,
  });

  final dynamic shift;
  final bool compact;
  final bool iconOnly;

  @override
  Widget build(BuildContext context) {
    final visual = BookingShiftVisual.resolve(shift);
    final brightness = Theme.of(context).brightness;
    final fg = visual.foreground(brightness);
    final bg = visual.background(brightness);
    final border = visual.border(brightness);
    final iconSize = compact ? 13.0 : 16.0;

    return Semantics(
      label: 'الفترة: ${visual.label}',
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 7 : 10,
          vertical: compact ? 3 : 5,
        ),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(compact ? 6 : 8),
          border: Border.all(color: border, width: 0.9),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(visual.icon, size: iconSize, color: fg),
            if (!iconOnly) ...[
              SizedBox(width: compact ? 4 : 6),
              Flexible(
                child: Text(
                  visual.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: compact ? 10.5 : 12.5,
                    fontWeight: FontWeight.w700,
                    color: fg,
                    height: 1.2,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
