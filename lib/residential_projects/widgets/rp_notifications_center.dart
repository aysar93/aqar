import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import '../models/rp_models.dart';
import '../screens/rp_admin_dashboard_screen.dart';
import '../screens/rp_appointments_screens.dart';
import '../screens/rp_manager_portal_screen.dart';
import '../screens/rp_owner_portal_screen.dart';
import '../screens/rp_projects_list_screen.dart';
import '../services/rp_service.dart';
import 'rp_crystal_theme.dart';
import 'rp_design_system.dart';

class RpNotificationItem {
  const RpNotificationItem({
    required this.id,
    required this.userId,
    required this.title,
    required this.body,
    required this.type,
    required this.isRead,
    this.projectId,
    this.requestId,
    this.targetRole,
    this.createdAt,
  });

  final String id;
  final String userId;
  final String title;
  final String body;
  final String type;
  final bool isRead;
  final String? projectId;
  final String? requestId;
  final String? targetRole;
  final DateTime? createdAt;

  factory RpNotificationItem.fromDoc(String id, Map<String, dynamic> m) {
    final ts = m['createdAt'];
    DateTime? dt;
    if (ts is Timestamp) dt = ts.toDate();
    if (ts is DateTime) dt = ts;
    return RpNotificationItem(
      id: id,
      userId: (m['userId'] ?? '').toString(),
      title: (m['title'] ?? 'إشعار المشاريع السكنية').toString(),
      body: (m['body'] ?? m['message'] ?? '').toString(),
      type: (m['type'] ?? '').toString(),
      isRead: m['isRead'] == true || m['read'] == true,
      projectId: m['projectId']?.toString(),
      requestId: m['requestId']?.toString(),
      targetRole: m['targetRole']?.toString(),
      createdAt: dt,
    );
  }
}

bool isResidentialNotification(Map<String, dynamic> m, {String? roleFilter}) {
  final type = (m['type'] ?? '').toString();
  final system = (m['system'] ?? '').toString();
  final isRp = system == 'residential_projects' || type.startsWith('rp_');
  if (!isRp) return false;
  if (roleFilter == null || roleFilter.isEmpty) return true;
  final tr = (m['targetRole'] ?? '').toString();
  return tr.isEmpty || tr == roleFilter;
}

/// Monochrome Crystal Bell icon with live unread badge for Residential Projects.
class RpNotificationBellButton extends StatelessWidget {
  const RpNotificationBellButton({
    super.key,
    this.roleFilter,
    this.onDarkAppBar = true,
    this.overrideItemsStream,
  });

  final String? roleFilter;
  final bool onDarkAppBar;
  final Stream<List<RpNotificationItem>>? overrideItemsStream;

  Stream<List<RpNotificationItem>> _streamForUid(String uid) {
    if (overrideItemsStream != null) return overrideItemsStream!;
    return FirebaseFirestore.instance
        .collection('notifications')
        .where('userId', isEqualTo: uid)
        .orderBy('createdAt', descending: true)
        .limit(60)
        .snapshots()
        .map(
          (snap) => snap.docs
              .where((d) => isResidentialNotification(d.data(), roleFilter: roleFilter))
              .map((d) => RpNotificationItem.fromDoc(d.id, d.data()))
              .toList(),
        );
  }

  @override
  Widget build(BuildContext context) {
    final uid = overrideItemsStream != null
        ? 'test_uid'
        : (Firebase.apps.isNotEmpty
            ? FirebaseAuth.instance.currentUser?.uid
            : null);
    final icColor =
        onDarkAppBar ? RpPalette.iconOnDark : RpPalette.iconColor(context);

    if (uid == null || uid.isEmpty) {
      return IconButton(
        tooltip: 'إشعارات المشاريع السكنية',
        onPressed: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => RpNotificationsCenterScreen(
                roleFilter: roleFilter,
                overrideItemsStream: overrideItemsStream,
              ),
            ),
          );
        },
        icon: Icon(Icons.notifications_outlined, size: 22, color: icColor),
      );
    }

    return StreamBuilder<List<RpNotificationItem>>(
      stream: _streamForUid(uid),
      builder: (context, snap) {
        final unreadCount = (snap.data ?? const <RpNotificationItem>[])
            .where((n) => !n.isRead)
            .length;
        return IconButton(
          tooltip: 'إشعارات المشاريع السكنية',
          onPressed: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => RpNotificationsCenterScreen(
                  roleFilter: roleFilter,
                  overrideItemsStream: overrideItemsStream,
                ),
              ),
            );
          },
          icon: Stack(
            clipBehavior: Clip.none,
            children: [
              Icon(Icons.notifications_outlined, size: 22, color: icColor),
              if (unreadCount > 0)
                Positioned(
                  top: -5,
                  right: -6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: RpPalette.gold,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: RpPalette.navy, width: 1.2),
                    ),
                    constraints: const BoxConstraints(minWidth: 17, minHeight: 17),
                    alignment: Alignment.center,
                    child: Text(
                      unreadCount > 9 ? '9+' : '$unreadCount',
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: RpPalette.navy,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Role-aware Residential Projects Notification Center.
class RpNotificationsCenterScreen extends StatefulWidget {
  const RpNotificationsCenterScreen({
    super.key,
    this.roleFilter,
    this.overrideItemsStream,
    this.onMarkReadOverride,
    this.onMarkAllReadOverride,
  });

  final String? roleFilter;
  final Stream<List<RpNotificationItem>>? overrideItemsStream;
  final Future<void> Function(String id)? onMarkReadOverride;
  final Future<void> Function(List<String> ids)? onMarkAllReadOverride;

  @override
  State<RpNotificationsCenterScreen> createState() =>
      _RpNotificationsCenterScreenState();
}

class _RpNotificationsCenterScreenState
    extends State<RpNotificationsCenterScreen> {
  int _limit = 40;
  bool _markingAll = false;

  Stream<List<RpNotificationItem>> _stream(String uid) {
    if (widget.overrideItemsStream != null) return widget.overrideItemsStream!;
    return FirebaseFirestore.instance
        .collection('notifications')
        .where('userId', isEqualTo: uid)
        .orderBy('createdAt', descending: true)
        .limit(_limit)
        .snapshots()
        .map(
          (snap) => snap.docs
              .where((d) => isResidentialNotification(
                    d.data(),
                    roleFilter: widget.roleFilter,
                  ))
              .map((d) => RpNotificationItem.fromDoc(d.id, d.data()))
              .toList(),
        );
  }

  Future<void> _markAsRead(RpNotificationItem item) async {
    if (item.isRead) return;
    if (widget.onMarkReadOverride != null) {
      await widget.onMarkReadOverride!(item.id);
      return;
    }
    try {
      await FirebaseFirestore.instance
          .collection('notifications')
          .doc(item.id)
          .set({'isRead': true, 'read': true}, SetOptions(merge: true));
    } catch (_) {}
  }

  Future<void> _markAllRead(List<RpNotificationItem> items) async {
    final unreadIds = items.where((e) => !e.isRead).map((e) => e.id).toList();
    if (unreadIds.isEmpty || _markingAll) return;
    setState(() => _markingAll = true);
    try {
      if (widget.onMarkAllReadOverride != null) {
        await widget.onMarkAllReadOverride!(unreadIds);
      } else {
        final batch = FirebaseFirestore.instance.batch();
        for (final id in unreadIds) {
          batch.set(
            FirebaseFirestore.instance.collection('notifications').doc(id),
            {'isRead': true, 'read': true},
            SetOptions(merge: true),
          );
        }
        await batch.commit();
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر تحديث حالة الإشعارات، حاول مجدداً.')),
        );
      }
    } finally {
      if (mounted) setState(() => _markingAll = false);
    }
  }

  void _openTarget(RpNotificationItem item) {
    final role = widget.roleFilter ?? item.targetRole ?? '';
    if (role == 'admin') {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const RpAdminDashboardScreen()),
      );
      return;
    }
    if (role == 'manager') {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const RpManagerPortalScreen()),
      );
      return;
    }
    if (role == 'owner') {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const RpOwnerPortalScreen()),
      );
      return;
    }
    if (item.type.contains('appointment')) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => RpCustomerAppointmentsScreen(service: RpService()),
        ),
      );
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const RpProjectsListScreen()),
    );
  }

  IconData _iconForType(String type) {
    if (type.contains('appointment')) return Icons.calendar_month_outlined;
    if (type.contains('sale') || type.contains('commission')) {
      return Icons.receipt_long_outlined;
    }
    if (type.contains('document')) return Icons.description_outlined;
    if (type.contains('complaint')) return Icons.report_problem_outlined;
    return Icons.apartment_outlined;
  }

  String _formatDate(DateTime? dt) {
    if (dt == null) return 'الآن';
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$y-$m-$d · $hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final uid = widget.overrideItemsStream != null
        ? 'test_uid'
        : (Firebase.apps.isNotEmpty
            ? FirebaseAuth.instance.currentUser?.uid
            : null);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final icColor = RpPalette.iconColor(context);

    return Theme(
      data: RpDesignSystem.theme(context),
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(
            backgroundColor: RpPalette.navy,
            foregroundColor: Colors.white,
            leading: IconButton(
              tooltip: 'رجوع',
              icon: const Icon(Icons.arrow_back_rounded,
                  size: 22, color: RpPalette.iconOnDark),
              onPressed: () => Navigator.maybePop(context),
            ),
            title: const Text('إشعارات المشاريع السكنية'),
          ),
          body: RpSafeBody(
            child: uid == null || uid.isEmpty
              ? const RpEmptyState(
                  icon: Icons.notifications_off_outlined,
                  title: 'يرجى تسجيل الدخول لعرض الإشعارات',
                )
              : StreamBuilder<List<RpNotificationItem>>(
                  stream: _stream(uid),
                  builder: (context, snap) {
                    if (snap.hasError) {
                      return RpEmptyState(
                        icon: Icons.wifi_off_outlined,
                        title: 'تعذر تحميل الإشعارات',
                        subtitle: 'تحقق من اتصال الإنترنت ثم أعد المحاولة.',
                        action: RpPrimaryButton(
                          label: 'إعادة المحاولة',
                          icon: Icons.refresh_rounded,
                          onPressed: () => setState(() {}),
                        ),
                      );
                    }
                    if (!snap.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final items = snap.data!;
                    if (items.isEmpty) {
                      return const RpEmptyState(
                        icon: Icons.notifications_none_outlined,
                        title: 'لا توجد إشعارات حالياً',
                        subtitle:
                            'ستظهر هنا تنبيهات الطلبات والمواعيد والتحديثات المعتمدة لمشاريعك.',
                      );
                    }
                    final unreadCount = items.where((e) => !e.isRead).length;
                    return Column(
                      children: [
                        if (unreadCount > 0)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'غير مقروء: $unreadCount',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: isDark ? RpPalette.gold : RpPalette.navy,
                                  ),
                                ),
                                TextButton.icon(
                                  onPressed: _markingAll
                                      ? null
                                      : () => _markAllRead(items),
                                  icon: Icon(Icons.done_all_rounded,
                                      size: 18, color: icColor),
                                  label: const Text('تحديد الكل كمقروء'),
                                ),
                              ],
                            ),
                          ),
                        Expanded(
                          child: ListView.separated(
                            padding: const EdgeInsets.all(16),
                            itemCount: items.length + (items.length >= _limit ? 1 : 0),
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 10),
                            itemBuilder: (_, i) {
                              if (i == items.length) {
                                return Center(
                                  child: OutlinedButton(
                                    onPressed: () => setState(() => _limit += 30),
                                    child: const Text('تحميل إشعارات أقدم'),
                                  ),
                                );
                              }
                              final item = items[i];
                              return InkWell(
                                borderRadius: BorderRadius.circular(16),
                                onTap: () async {
                                  await _markAsRead(item);
                                  if (mounted) _openTarget(item);
                                },
                                child: Container(
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: item.isRead
                                        ? (isDark
                                            ? const Color(0xFF111C33)
                                            : Colors.white)
                                        : RpPalette.gold.withValues(
                                            alpha: isDark ? 0.14 : 0.10),
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: item.isRead
                                          ? (isDark
                                              ? Colors.white.withValues(alpha: 0.12)
                                              : RpPalette.iconLight.withValues(alpha: 0.2))
                                          : RpPalette.gold.withValues(alpha: 0.65),
                                    ),
                                  ),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      RpCrystalIcon(
                                        icon: _iconForType(item.type),
                                        boxSize: 40,
                                        size: 20,
                                        isActive: !item.isRead,
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    item.title,
                                                    style: TextStyle(
                                                      fontSize: 14,
                                                      fontWeight: item.isRead
                                                          ? FontWeight.w700
                                                          : FontWeight.w800,
                                                      color: isDark
                                                          ? RpPalette.pearl
                                                          : RpPalette.navy,
                                                    ),
                                                  ),
                                                ),
                                                if (!item.isRead)
                                                  Container(
                                                    width: 8,
                                                    height: 8,
                                                    decoration: const BoxDecoration(
                                                      color: RpPalette.gold,
                                                      shape: BoxShape.circle,
                                                    ),
                                                  ),
                                              ],
                                            ),
                                            if (item.body.isNotEmpty) ...[
                                              const SizedBox(height: 4),
                                              Text(
                                                item.body,
                                                style: TextStyle(
                                                  fontSize: 12.5,
                                                  height: 1.4,
                                                  color: icColor,
                                                ),
                                              ),
                                            ],
                                            const SizedBox(height: 6),
                                            Text(
                                              _formatDate(item.createdAt),
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: icColor.withValues(alpha: 0.8),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    );
                  },
                ),
          ),
        ),
      ),
    );
  }
}
