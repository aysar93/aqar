import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../models/analytics_models.dart';

class AnalyticsStatCard extends StatelessWidget {
  const AnalyticsStatCard({
    super.key,
    required this.title,
    required this.value,
    required this.icon,
    this.subtitle,
    this.onTap,
  });
  final String title, value;
  final String? subtitle;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    return Material(
        color: cs.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: isDark ? Colors.white12 : AppTheme.lightBorderColor,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, color: AppTheme.primaryColor, size: 20),
                const SizedBox(height: 8),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(value,
                      maxLines: 1,
                      style: TextStyle(
                          color: cs.onSurface,
                          fontSize: 25,
                          height: 1.15,
                          fontWeight: FontWeight.w700)),
                ),
                const SizedBox(height: 4),
                Text(title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: cs.onSurfaceVariant, fontSize: 12.5)),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(subtitle!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(color: cs.onSurfaceVariant, fontSize: 10.5)),
                ],
              ],
            ),
          ),
        ),
      );
  }
}

class PeriodSelector extends StatelessWidget {
  const PeriodSelector(
      {super.key, required this.value, required this.onChanged});
  final AnalyticsPeriod value;
  final ValueChanged<AnalyticsPeriod> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    return Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: cs.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isDark ? Colors.white12 : AppTheme.lightBorderColor,
          ),
        ),
        child: Row(
          children: AnalyticsPeriod.values.map((period) {
            final selected = period == value;
            return Expanded(
              child: Material(
                color: selected ? AppTheme.primaryColor : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () {
                    if (!selected) onChanged(period);
                  },
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
                    child: Text(period.label,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: selected
                              ? (isDark ? AppTheme.backgroundColor : Colors.white)
                              : cs.onSurfaceVariant,
                          fontSize: 12,
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w500,
                        )),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      );
  }
}

class VisitsBars extends StatelessWidget {
  const VisitsBars({super.key, required this.points});
  final List<ChartPoint> points;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (points.isEmpty) {
      return SizedBox(
        height: 110,
        child: Center(
            child: Text('لا توجد جلسات مسجلة خلال الفترة',
                style: TextStyle(color: cs.onSurfaceVariant))),
      );
    }
    final maximum =
        points.map((point) => point.value).reduce((a, b) => a > b ? a : b);
    return SizedBox(
      height: 150,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: points.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (_, index) {
          final point = points[index];
          return SizedBox(
            width: 42,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text('${point.value}',
                    style: TextStyle(
                        color: cs.onSurfaceVariant, fontSize: 11)),
                const SizedBox(height: 8),
                Container(
                  width: 24,
                  height: 90 * point.value / (maximum == 0 ? 1 : maximum),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryColor,
                    borderRadius: BorderRadius.circular(5),
                  ),
                ),
                const SizedBox(height: 8),
                Text(point.label,
                    maxLines: 1,
                    style:
                        TextStyle(color: cs.onSurfaceVariant, fontSize: 10)),
              ],
            ),
          );
        },
      ),
    );
  }
}
