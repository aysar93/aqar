import 'package:flutter/material.dart';
import '../models/rp_models.dart';

/// Verified Residential Complex icon-only badge (transparent background, no frame/text).
/// Shown ONLY when `project.isVerified` (admin-approved verificationStatus == 'verified').
/// Tapping opens the verification confirmation dialog.
class RpVerifiedBadge extends StatelessWidget {
  const RpVerifiedBadge({
    super.key,
    this.size = 20,
    this.compact = false,
  });

  final double size;
  final bool compact;

  static const String dialogBodyParagraph1 =
      'تشير شارة التوثيق إلى أن إدارة منصة عقارات الانبار قد راجعت المستندات والبيانات المطلوبة للمجمع، واستكملت إجراءات التوثيق المعتمدة لديها.';
  static const String dialogBodyParagraph2 =
      'ويُنصح العملاء بالاطلاع على تفاصيل الوحدة والتحقق من المستندات والعقود ذات الصلة قبل إتمام أي اتفاق.';

  void _showDialog(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final bodyColor = isDark
        ? Colors.white.withValues(alpha: 0.86)
        : RpPalette.navy.withValues(alpha: 0.82);
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: cardBg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(
              color: RpPalette.gold.withValues(alpha: 0.35),
              width: 1,
            ),
          ),
          titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
          contentPadding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
          actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          title: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.verified_rounded, color: RpPalette.gold, size: 22),
              SizedBox(width: 8),
              Text(
                'مجمع موثّق',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                dialogBodyParagraph1,
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.6,
                  color: bodyColor,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                dialogBodyParagraph2,
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.6,
                  color: bodyColor,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('حسناً'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final iconSize = compact ? (size > 18 ? 18.0 : size) : size;
    return GestureDetector(
      key: const ValueKey('rp_verified_complex_badge'),
      behavior: HitTestBehavior.opaque,
      onTap: () => _showDialog(context),
      child: Icon(
        Icons.verified_rounded,
        color: RpPalette.gold,
        size: iconSize,
      ),
    );
  }
}
