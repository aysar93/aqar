import 'package:flutter/material.dart';

/// Descriptor for a single section tile inside [AdminSectionIconGrid].
class AdminSectionTileItem {
  const AdminSectionTileItem({
    required this.id,
    required this.icon,
    required this.title,
    this.activeIcon,
    this.subtitle,
    this.badgeCount,
    this.accentColor,
    this.alertBadge = false,
    this.tileKey,
  });

  final String id;
  final IconData icon;
  final IconData? activeIcon;
  final String title;
  final String? subtitle;
  final int? badgeCount;
  final Color? accentColor;
  final bool alertBadge;
  final Key? tileKey;
}

/// Unified, responsive luxury icon-grid navigation component shared across
/// Admin hubs (Campaigns & Stories Management, Representatives Management, etc.).
///
/// Follows the official Aqar Al-Anbar editorial visual identity:
/// - Navy `#0F172A`, Gold `#C5A16B`, Pearl `#F8FAFC`
/// - Full RTL Arabic alignment & adaptive Light/Dark WCAG contrast
/// - Responsive grid columns (never a cramped horizontal top chip strip)
class AdminSectionIconGrid extends StatelessWidget {
  const AdminSectionIconGrid({
    super.key,
    required this.items,
    required this.selectedId,
    required this.onSelected,
    this.headerTitle,
    this.headerTrailing,
    this.padding = const EdgeInsets.fromLTRB(14, 12, 14, 10),
  });

  static const Color brandNavy = Color(0xFF0F172A);
  static const Color brandGold = Color(0xFFC5A16B);
  static const Color brandGoldLight = Color(0xFFE5C896);
  static const Color brandPearl = Color(0xFFF8FAFC);

  final List<AdminSectionTileItem> items;
  final String selectedId;
  final ValueChanged<String> onSelected;
  final String? headerTitle;
  final Widget? headerTrailing;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceBg = isDark ? const Color(0xFF131D2E) : Colors.white;
    final borderColor =
        isDark ? const Color(0xFF263449) : const Color(0xFFE2E8F0);
    final titleColor = isDark ? brandPearl : brandNavy;

    return Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (headerTitle != null || headerTrailing != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  Container(
                    width: 4,
                    height: 18,
                    decoration: BoxDecoration(
                      color: brandGold,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (headerTitle != null)
                    Expanded(
                      child: Text(
                        headerTitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                          color: titleColor,
                        ),
                      ),
                    ),
                  if (headerTrailing != null) headerTrailing!,
                ],
              ),
            ),
          LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final int columns;
              if (width < 320) {
                columns = 2;
              } else if (width < 560) {
                columns = 3;
              } else if (width < 840) {
                columns = 4;
              } else {
                columns = 5;
              }

              const spacing = 10.0;
              final tileWidth =
                  (width - (spacing * (columns - 1))) / columns;

              return Wrap(
                spacing: spacing,
                runSpacing: spacing,
                children: items.map((item) {
                  final selected = item.id == selectedId;
                  return SizedBox(
                    width: tileWidth,
                    child: _AdminSectionTile(
                      item: item,
                      selected: selected,
                      isDark: isDark,
                      surfaceBg: surfaceBg,
                      borderColor: borderColor,
                      onTap: () => onSelected(item.id),
                    ),
                  );
                }).toList(),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _AdminSectionTile extends StatelessWidget {
  const _AdminSectionTile({
    required this.item,
    required this.selected,
    required this.isDark,
    required this.surfaceBg,
    required this.borderColor,
    required this.onTap,
  });

  final AdminSectionTileItem item;
  final bool selected;
  final bool isDark;
  final Color surfaceBg;
  final Color borderColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = item.accentColor ?? AdminSectionIconGrid.brandGold;

    final Color cardBg;
    final Color cardBorder;
    final Color iconBoxBg;
    final Color iconColor;
    final Color labelColor;

    if (selected) {
      cardBg = isDark
          ? const Color(0xFF1D2B42)
          : AdminSectionIconGrid.brandNavy;
      cardBorder = AdminSectionIconGrid.brandGold;
      iconBoxBg = AdminSectionIconGrid.brandGold.withValues(
        alpha: isDark ? 0.24 : 0.22,
      );
      iconColor = AdminSectionIconGrid.brandGoldLight;
      labelColor = AdminSectionIconGrid.brandPearl;
    } else {
      cardBg = surfaceBg;
      cardBorder = borderColor;
      iconBoxBg = accent.withValues(alpha: isDark ? 0.16 : 0.12);
      iconColor = isDark
          ? Color.lerp(accent, Colors.white, 0.25) ?? accent
          : Color.lerp(accent, AdminSectionIconGrid.brandNavy, 0.28) ?? accent;
      labelColor = isDark
          ? const Color(0xFFE2E8F0)
          : AdminSectionIconGrid.brandNavy;
    }

    final showBadge = item.badgeCount != null &&
        (item.badgeCount! > 0 || !item.alertBadge);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: item.tileKey,
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 11),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: cardBorder,
              width: selected ? 1.5 : 1.0,
            ),
            boxShadow: [
              BoxShadow(
                color: (selected
                        ? AdminSectionIconGrid.brandGold
                        : Colors.black)
                    .withValues(alpha: selected ? 0.18 : (isDark ? 0.18 : 0.05)),
                blurRadius: selected ? 12 : 6,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              SizedBox(
                width: double.infinity,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: iconBoxBg,
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(
                          color: (selected
                                  ? AdminSectionIconGrid.brandGold
                                  : accent)
                              .withValues(alpha: selected ? 0.55 : 0.22),
                        ),
                      ),
                      child: Icon(
                        selected ? (item.activeIcon ?? item.icon) : item.icon,
                        size: 21,
                        color: iconColor,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 11.5,
                        fontWeight:
                            selected ? FontWeight.w800 : FontWeight.w700,
                        color: labelColor,
                        height: 1.25,
                      ),
                    ),
                    if (item.subtitle != null &&
                        item.subtitle!.trim().isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        item.subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 9.5,
                          color: selected
                              ? AdminSectionIconGrid.brandPearl
                                  .withValues(alpha: 0.72)
                              : (isDark
                                  ? const Color(0xFF94A3B8)
                                  : const Color(0xFF64748B)),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (showBadge)
                Positioned(
                  top: -4,
                  left: -2,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: item.alertBadge
                          ? const Color(0xFFDC2626)
                          : (selected
                              ? AdminSectionIconGrid.brandGold
                              : (isDark
                                  ? const Color(0xFF24344D)
                                  : const Color(0xFFE2E8F0))),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      '${item.badgeCount}',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: item.alertBadge
                            ? Colors.white
                            : (selected
                                ? AdminSectionIconGrid.brandNavy
                                : (isDark
                                    ? AdminSectionIconGrid.brandPearl
                                    : AdminSectionIconGrid.brandNavy)),
                        height: 1.1,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
