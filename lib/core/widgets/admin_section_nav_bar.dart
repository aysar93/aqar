import 'package:flutter/material.dart';

/// Descriptor for a single item inside [AdminSectionNavBar].
class AdminSectionNavItem {
  const AdminSectionNavItem({
    required this.id,
    required this.icon,
    required this.title,
    this.activeIcon,
    this.badgeCount,
    this.alertBadge = false,
    this.itemKey,
  });

  final String id;
  final IconData icon;
  final IconData? activeIcon;
  final String title;
  final int? badgeCount;
  final bool alertBadge;
  final Key? itemKey;
}

/// Unified, sleek, compact horizontal icon navigation bar for Admin hubs
/// (Representatives Management, Stories & Campaigns Management, etc.).
///
/// - Compact height (~64px) — never wastes vertical screen space
/// - Small clear icon stacked above concise Arabic label
/// - Subtle `#C5A16B` gold bottom indicator & calm active tint
/// - Smooth horizontal scroll with auto-scroll to active item
/// - Full RTL + adaptive Light & Dark Mode contrast
class AdminSectionNavBar extends StatefulWidget {
  const AdminSectionNavBar({
    super.key,
    required this.items,
    required this.selectedId,
    required this.onSelected,
  });

  static const Color brandNavy = Color(0xFF0F172A);
  static const Color brandGold = Color(0xFFC5A16B);
  static const Color brandGoldLight = Color(0xFFE5C896);
  static const Color brandGoldDarkText = Color(0xFF8C672A);
  static const Color brandPearl = Color(0xFFF8FAFC);

  final List<AdminSectionNavItem> items;
  final String selectedId;
  final ValueChanged<String> onSelected;

  @override
  State<AdminSectionNavBar> createState() => _AdminSectionNavBarState();
}

class _AdminSectionNavBarState extends State<AdminSectionNavBar> {
  final Map<String, GlobalKey> _itemKeys = <String, GlobalKey>{};

  GlobalKey _keyFor(String id) =>
      _itemKeys.putIfAbsent(id, () => GlobalKey());

  @override
  void didUpdateWidget(covariant AdminSectionNavBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedId != widget.selectedId) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _ensureSelectedVisible());
    }
  }

  void _ensureSelectedVisible() {
    final ctx = _itemKeys[widget.selectedId]?.currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      alignment: 0.5,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final barBg = isDark ? const Color(0xFF10192B) : Colors.white;
    final hairline = isDark ? const Color(0xFF1F2D44) : const Color(0xFFE2E8F0);
    final activeBg = AdminSectionNavBar.brandGold.withValues(
      alpha: isDark ? 0.14 : 0.12,
    );
    final activeIconColor = isDark
        ? AdminSectionNavBar.brandGoldLight
        : AdminSectionNavBar.brandGoldDarkText;
    final activeTextColor = isDark
        ? AdminSectionNavBar.brandPearl
        : AdminSectionNavBar.brandNavy;
    final inactiveColor =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: barBg,
        border: Border(
          bottom: BorderSide(color: hairline, width: 1),
        ),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          children: widget.items.map((item) {
            final selected = item.id == widget.selectedId;
            final showBadge = item.badgeCount != null && item.badgeCount! > 0;
            return Padding(
              key: _keyFor(item.id),
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  key: item.itemKey,
                  borderRadius: BorderRadius.circular(11),
                  onTap: () => widget.onSelected(item.id),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    constraints: const BoxConstraints(minWidth: 68),
                    padding: const EdgeInsets.fromLTRB(10, 6, 10, 5),
                    decoration: BoxDecoration(
                      color: selected ? activeBg : Colors.transparent,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Icon(
                              selected
                                  ? (item.activeIcon ?? item.icon)
                                  : item.icon,
                              size: 19,
                              color: selected ? activeIconColor : inactiveColor,
                            ),
                            if (showBadge)
                              Positioned(
                                top: -5,
                                left: -10,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4.5,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: item.alertBadge
                                        ? const Color(0xFFDC2626)
                                        : AdminSectionNavBar.brandGold,
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                  child: Text(
                                    item.badgeCount! > 99
                                        ? '99+'
                                        : '${item.badgeCount}',
                                    style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 9,
                                      fontWeight: FontWeight.w800,
                                      color: item.alertBadge
                                          ? Colors.white
                                          : AdminSectionNavBar.brandNavy,
                                      height: 1.1,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 10.5,
                            fontWeight:
                                selected ? FontWeight.w700 : FontWeight.w600,
                            color: selected ? activeTextColor : inactiveColor,
                            height: 1.15,
                          ),
                        ),
                        const SizedBox(height: 4),
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          height: 2.5,
                          width: selected ? 26 : 0,
                          decoration: BoxDecoration(
                            color: AdminSectionNavBar.brandGold,
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }
}
