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

  void _showDialog(BuildContext context) {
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
