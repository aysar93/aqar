import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/network_connectivity_service.dart';

/// غلاف مركزي يظهر تنبيه انقطاع/عودة الإنترنت في أعلى جميع صفحات التطبيق
/// دون تغطية المحتوى أو تعطيل التفاعل المحلي.
class ConnectivityBannerOverlay extends StatelessWidget {
  const ConnectivityBannerOverlay({
    super.key,
    required this.child,
  });

  final Widget child;

  static const Color _navy = Color(0xFF0F172A);
  static const Color _gold = Color(0xFFC5A16B);
  static const Color _pearl = Color(0xFFF8FAFC);

  @override
  Widget build(BuildContext context) {
    final connectivity = Provider.of<NetworkConnectivityService?>(context);
    if (connectivity == null) {
      return child;
    }

    final isOffline = connectivity.isOffline;
    final showReconnected = !isOffline && connectivity.showReconnectedNotice;
    final showBanner = isOffline || showReconnected;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Column(
      children: [
        AnimatedSize(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: showBanner
              ? _ConnectivityStatusBanner(
                  isOffline: isOffline,
                  isDark: isDark,
                )
              : const SizedBox.shrink(),
        ),
        Expanded(child: child),
      ],
    );
  }
}

class _ConnectivityStatusBanner extends StatelessWidget {
  const _ConnectivityStatusBanner({
    required this.isOffline,
    required this.isDark,
  });

  final bool isOffline;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final bgColor = isOffline
        ? (isDark ? ConnectivityBannerOverlay._navy : const Color(0xFF1E293B))
        : (isDark ? const Color(0xFF132A24) : const Color(0xFF0F2F28));
    final borderColor = isOffline
        ? ConnectivityBannerOverlay._gold
        : const Color(0xFF2DD4BF);
    final iconColor = isOffline
        ? ConnectivityBannerOverlay._gold
        : const Color(0xFF2DD4BF);

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Material(
        color: bgColor,
        elevation: 2,
        child: Container(
          width: double.infinity,
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: borderColor.withValues(alpha: 0.75),
                width: 1.2,
              ),
            ),
          ),
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                children: [
                  Icon(
                    isOffline
                        ? Icons.wifi_off_rounded
                        : Icons.wifi_rounded,
                    color: iconColor,
                    size: 18,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      isOffline
                          ? 'لا يوجد اتصال بالإنترنت — بعض الخدمات قد لا تعمل حالياً'
                          : 'تمت استعادة الاتصال بالإنترنت',
                      style: const TextStyle(
                        color: ConnectivityBannerOverlay._pearl,
                        fontFamily: 'Cairo',
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        height: 1.3,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
