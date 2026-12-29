import 'package:flutter/material.dart';
import '../models/rp_models.dart';

/// Verified Residential Complex badge visually aligned with OfficeVerifiedBadge
/// and OfficeProfileScreen's _VerifiedBadge.
/// Shown ONLY when `project.isVerified` (admin-approved verificationStatus == 'verified').
class RpVerifiedBadge extends StatelessWidget {
  const RpVerifiedBadge({
    super.key,
    this.label = 'مجمع موثّق',
    this.compact = false,
  });

  final String label;
  final bool compact;

  void _showExplanation(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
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
          content: const Text(
            'تمت مراجعة المستندات المقدمة من إدارة المنصة وفق إجراءات التوثيق المعتمدة لديها.\n\n'
            'ملاحظة: يقتصر التوثيق على مراجعة الوثائق المرفوعة داخلياً عبر منصة عقارات الأنبار ولا يُعد بديلاً عن التسجيل العقاري الرسمي أو ضماناً قانونياً حكومياً.',
            style: TextStyle(height: 1.55, fontSize: 13),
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
    return GestureDetector(
      key: const ValueKey('rp_verified_complex_badge'),
      onTap: () => _showExplanation(context),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 7 : 9,
          vertical: compact ? 3.5 : 5,
        ),
        decoration: BoxDecoration(
          color: RpPalette.gold.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: RpPalette.gold.withValues(alpha: 0.48),
            width: 0.9,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: compact ? 15 : 17,
              height: compact ? 15 : 17,
              decoration: const BoxDecoration(
                color: RpPalette.gold,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.check_rounded,
                size: compact ? 10 : 12,
                color: RpPalette.navy,
              ),
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                color: RpPalette.gold,
                fontSize: compact ? 10.5 : 11,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
