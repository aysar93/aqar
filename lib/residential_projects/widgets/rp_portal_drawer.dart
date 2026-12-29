import 'package:flutter/material.dart';
import '../models/rp_models.dart';

class RpPortalSection {
  const RpPortalSection({
    required this.group,
    required this.title,
    required this.icon,
  });

  final String group;
  final String title;
  final IconData icon;
}

/// Shared vertical grouped navigation drawer used by Admin, Manager, and Owner portals.
/// Strictly uses neutral-gray monochrome line icons and full Arabic RTL layout.
class RpPortalDrawer extends StatelessWidget {
  const RpPortalDrawer({
    super.key,
    required this.headerTitle,
    required this.sections,
    required this.selectedIndex,
    required this.onSelect,
  });

  final String headerTitle;
  final List<RpPortalSection> sections;
  final int selectedIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final iconColor = RpPalette.iconColor(context);
    final groups = <String, List<int>>{};
    for (int i = 0; i < sections.length; i++) {
      groups.putIfAbsent(sections[i].group, () => []).add(i);
    }

    return Drawer(
      child: SafeArea(
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              color: RpPalette.navy,
              child: Row(
                children: [
                  const Icon(
                    Icons.apartment_outlined,
                    size: 24,
                    color: RpPalette.iconOnDark,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      headerTitle,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'إغلاق القائمة',
                    icon: const Icon(
                      Icons.close_outlined,
                      color: RpPalette.iconOnDark,
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 8),
                children: [
                  for (final entry in groups.entries) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: Text(
                        entry.key,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: iconColor,
                        ),
                      ),
                    ),
                    for (final idx in entry.value)
                      ListTile(
                        dense: true,
                        selected: selectedIndex == idx,
                        selectedTileColor:
                            RpPalette.gold.withValues(alpha: 0.16),
                        leading: Icon(
                          sections[idx].icon,
                          size: RpPalette.iconSize,
                          color: iconColor,
                        ),
                        title: Text(
                          sections[idx].title,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: selectedIndex == idx
                                ? FontWeight.bold
                                : FontWeight.normal,
                          ),
                        ),
                        onTap: () {
                          onSelect(idx);
                          Navigator.of(context).pop();
                        },
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Compact header strip showing a lowered 3-line drawer trigger on the right
/// (never overlapping the AppBar Back button and with zero duplicate left button).
class RpPortalSectionBar extends StatelessWidget {
  const RpPortalSectionBar({
    super.key,
    required this.section,
    required this.cardBg,
    required this.onOpenMenu,
    this.menuTooltip = 'قائمة الأقسام',
  });

  final RpPortalSection section;
  final Color cardBg;
  final VoidCallback onOpenMenu;
  final String menuTooltip;

  @override
  Widget build(BuildContext context) {
    final iconColor = RpPalette.iconColor(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 8),
      decoration: BoxDecoration(
        color: cardBg,
        border: Border(
          bottom: BorderSide(color: Colors.grey.withValues(alpha: 0.18)),
        ),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: menuTooltip,
            padding: const EdgeInsets.only(top: 2),
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            icon: Icon(Icons.menu_outlined, size: 22, color: iconColor),
            onPressed: onOpenMenu,
          ),
          const SizedBox(width: 6),
          Icon(section.icon, size: 18, color: iconColor),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              section.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
