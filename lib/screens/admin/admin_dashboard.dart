import '../../banners/banner_service.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'admin_chat_list_screen.dart';
import 'property_management_screen.dart';
import 'users_management_screen.dart';
import '../../representatives/admin/admin_representatives_dashboard.dart';
import 'comments_management_screen.dart';
import 'notifications_management_screen.dart';
import 'settings_screen.dart';
import '../send_notification_screen.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'banner_management_screen.dart';
import 'property_requests/admin_property_requests_screen.dart';
import 'office_management_screen.dart';
import 'property_publish_limits_screen.dart';
import '../../app_updates/app_updates_management_screen.dart';
import '../../analytics/screens/analytics_dashboard_screen.dart';
import '../../reels/admin/reels_admin_screen.dart';
import 'content_reports_screen.dart';
import 'payment_account_settings_screen.dart';
import '../../bookings/admin/booking_admin_dashboard_screen.dart';
import '../../bookings/admin/booking_reels_admin_screen.dart';
import '../../campaigns/admin/admin_campaigns_dashboard_screen.dart';

class AdminDashboard extends StatefulWidget {
  const AdminDashboard({
    super.key,
    this.paymentSettingsCallOverride,
  });

  final Future<Map<String, dynamic>> Function(String, Map<String, dynamic>)?
      paymentSettingsCallOverride;

  @override
  State<AdminDashboard> createState() => _AdminDashboardState();
}

class _AdminDashboardState extends State<AdminDashboard> {
  Stream<QuerySnapshot<Map<String, dynamic>>> _safeSnapshots(
    Query<Map<String, dynamic>> Function() buildQuery,
  ) {
    if (Firebase.apps.isEmpty) return const Stream.empty();
    return buildQuery().snapshots();
  }

  late final Stream<QuerySnapshot<Map<String, dynamic>>> _officeRequests =
      _safeSnapshots(
    () => FirebaseFirestore.instance
        .collection('officeRequests')
        .where('status', isEqualTo: 'pending'),
  );
  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final onSurface = isDark ? Colors.white : const Color(0xFF0F172A);
    final bgColor = isDark ? const Color(0xff0F172A) : const Color(0xFFF8FAFC);
    final cardColor = isDark ? const Color(0xff1E293B) : Colors.white;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: bgColor,
        appBar: AppBar(
          backgroundColor: bgColor,
          elevation: 0,
          centerTitle: true,
          title: const Text(
            "لوحة إدارة عقارات الانبار",
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Text(
              "مرحباً بك",
              style: TextStyle(
                color: onSurface.withValues(alpha: 0.70),
                fontSize: 16,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              "لوحة التحكم",
              style: TextStyle(
                color: onSurface,
                fontSize: 30,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 25),
            StreamBuilder<QuerySnapshot>(
              stream: _safeSnapshots(
                () => FirebaseFirestore.instance
                    .collection('promo_campaigns')
                    .where('status', isEqualTo: 'published'),
              ),
              builder: (context, snapshot) => adminButton(
                context,
                icon: Icons.auto_stories_rounded,
                title: 'إدارة القصص والحملات',
                subtitle: 'إنشاء وجدولة ومعاينة القصص الترويجية والدعوات التوجيهية',
                color: const Color(0xffC5A16B),
                page: const AdminCampaignsDashboardScreen(),
                badgeCount: snapshot.data?.docs.length ?? 0,
              ),
            ),
            StreamBuilder<QuerySnapshot>(
              stream: _safeSnapshots(
                () => FirebaseFirestore.instance
                    .collection('property_reports')
                    .where('status', isEqualTo: 'open'),
              ),
              builder: (context, propSnap) => StreamBuilder<QuerySnapshot>(
                stream: _safeSnapshots(
                  () => FirebaseFirestore.instance
                      .collection('office_reports')
                      .where('status', isEqualTo: 'open'),
                ),
                builder: (context, officeSnap) {
                  final openCount = (propSnap.data?.docs.length ?? 0) +
                      (officeSnap.data?.docs.length ?? 0);
                  return adminButton(
                    context,
                    icon: Icons.flag_outlined,
                    title: 'بلاغات العقارات والمكاتب',
                    subtitle: openCount > 0
                        ? '$openCount بلاغ مفتوح بانتظار المراجعة'
                        : 'مراجعة البلاغات ومتابعة حالتها والإجراءات المتخذة',
                    color: const Color(0xFF64748B),
                    page: const ContentReportsScreen(),
                    badgeCount: openCount,
                  );
                },
              ),
            ),
            adminButton(
              context,
              icon: Icons.analytics_rounded,
              title: "إحصائيات النشاط",
              subtitle: "المتصلون الآن والزيارات والجلسات",
              color: Colors.green,
              page: const AnalyticsDashboardScreen(),
            ),
            StreamBuilder<QuerySnapshot>(
              stream: _safeSnapshots(
                () => FirebaseFirestore.instance
                    .collection('reel_reports')
                    .where('status', isEqualTo: 'open'),
              ),
              builder: (context, snapshot) => adminButton(
                context,
                icon: Icons.video_collection_rounded,
                title: 'إدارة الريلز',
                subtitle: 'النشر والجدولة والإحصائيات والبلاغات',
                color: const Color(0xffC5A16B),
                page: const ReelsAdminScreen(),
                badgeCount: snapshot.data?.docs.length ?? 0,
              ),
            ),
            StreamBuilder<QuerySnapshot>(
              stream: _safeSnapshots(
                () => FirebaseFirestore.instance
                    .collection('booking_reel_reports')
                    .where('status', isEqualTo: 'open'),
              ),
              builder: (context, snapshot) => adminButton(
                context,
                icon: Icons.video_library_rounded,
                title: 'إدارة ريلزات الحجوزات',
                subtitle: 'استعراض الفيديوهات، البلاغات، والتحكم بالظهور',
                color: const Color(0xffC5A16B),
                page: const BookingReelsAdminScreen(),
                badgeCount: snapshot.data?.docs.length ?? 0,
              ),
            ),
            StreamBuilder<QuerySnapshot>(
              stream: _safeSnapshots(
                () => FirebaseFirestore.instance
                    .collection("properties")
                    .where(
                      "status",
                      isEqualTo: "pending",
                    ),
              ),
              builder: (context, snapshot) {
                final int pendingProperties =
                    snapshot.hasData ? snapshot.data!.docs.length : 0;

                return adminButton(
                  context,
                  icon: Icons.home_work_rounded,
                  title: "إدارة العقارات",
                  subtitle: pendingProperties > 0
                      ? "$pendingProperties عقار بانتظار المراجعة"
                      : "إدارة جميع العقارات",
                  color: Colors.orange,
                  page: const PropertyManagementScreen(),
                  badgeCount: pendingProperties,
                );
              },
            ),
            StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: _officeRequests,
              builder: (context, snapshot) {
                final count = snapshot.data?.docs.length ?? 0;
                return adminButton(
                  context,
                  icon: Icons.business_rounded,
                  title: 'إدارة المكاتب',
                  subtitle: count > 0
                      ? '$count طلب انضمام بانتظار المراجعة'
                      : 'إدارة واعتماد المكاتب العقارية',
                  color: const Color(0xffC5A16B),
                  page: const OfficeManagementScreen(),
                  badgeCount: count,
                );
              },
            ),
            StreamBuilder<QuerySnapshot>(
              stream: _safeSnapshots(
                () => FirebaseFirestore.instance
                    .collection('bookings')
                    .where('status', isEqualTo: 'requested'),
              ),
              builder: (context, snapshot) {
                final count = snapshot.data?.docs.length ?? 0;
                return adminButton(
                  context,
                  icon: Icons.event_available_rounded,
                  title: 'إدارة الحجوزات',
                  subtitle: count > 0
                      ? '$count طلب حجز بانتظار المراجعة'
                      : 'الأماكن والحجوزات والمدفوعات والتقارير',
                  color: const Color(0xffC5A16B),
                  page: const BookingAdminDashboardScreen(),
                  badgeCount: count,
                );
              },
            ),
            adminButton(
              context,
              icon: Icons.account_balance_wallet_rounded,
              title: 'إدارة حسابات الدفع',
              subtitle: 'حسابات كي وزين كاش المشتركة للاشتراكات والحجوزات',
              color: const Color(0xffC5A16B),
              page: PaymentAccountSettingsScreen(
                call: widget.paymentSettingsCallOverride ?? paymentSettingsCall,
              ),
            ),
            StreamBuilder<QuerySnapshot>(
              stream: _safeSnapshots(
                () => FirebaseFirestore.instance
                    .collection("property_requests")
                    .where(
                      "status",
                      isEqualTo: "pending",
                    ),
              ),
              builder: (context, snapshot) {
                final int pendingRequests =
                    snapshot.hasData ? snapshot.data!.docs.length : 0;

                return adminButton(
                  context,
                  icon: Icons.manage_search_rounded,
                  title: "طلبات العقارات",
                  subtitle: pendingRequests > 0
                      ? "$pendingRequests طلب بانتظار المراجعة"
                      : "لا توجد طلبات بانتظار المراجعة",
                  color: const Color(0xffC5A16B),
                  page: const AdminPropertyRequestsScreen(),
                  badgeCount: pendingRequests,
                );
              },
            ),
            adminButton(
              context,
              icon: Icons.tune_rounded,
              title: 'إدارة حدود نشر العقارات',
              subtitle: 'التحكم بالحد اليومي العام والاستثناءات (المكاتب مستثناة)',
              color: const Color(0xFF64748B),
              page: const PropertyPublishLimitsScreen(),
            ),
            adminButton(
              context,
              icon: Icons.people_alt_rounded,
              title: "إدارة المستخدمين",
              subtitle: "المستخدمون والأدمن",
              color: Colors.blue,
              page: const UsersManagementScreen(),
            ),
            adminButton(
              context,
              icon: Icons.badge_rounded,
              title: "إدارة المندوبين",
              subtitle: "المندوبون، الفرص، الإحالات، العمولات والتقارير",
              color: const Color(0xffC5A16B),
              page: const AdminRepresentativesDashboard(),
            ),
            adminButton(
              context,
              icon: Icons.comment_rounded,
              title: "إدارة التعليقات",
              subtitle: "التعليقات والردود",
              color: Colors.green,
              page: const CommentsManagementScreen(),
            ),
            adminButton(
              context,
              icon: Icons.notifications_active_rounded,
              title: "إدارة التنبيهات",
              subtitle: "عرض وإدارة التنبيهات",
              color: Colors.red,
              page: const NotificationsManagementScreen(),
            ),
            StreamBuilder<QuerySnapshot>(
              stream: _safeSnapshots(
                () => FirebaseFirestore.instance.collection("chats"),
              ),
              builder: (context, snapshot) {
                int unreadCount = 0;

                if (snapshot.hasData) {
                  for (var doc in snapshot.data!.docs) {
                    final data = doc.data() as Map<String, dynamic>;

                    unreadCount += (data["unreadAdmin"] ?? 0) as int;
                  }
                }

                return Container(
                  margin: const EdgeInsets.only(bottom: 16),
                  child: Material(
                    color: cardColor,
                    borderRadius: BorderRadius.circular(20),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const AdminChatListScreen(),
                          ),
                        );
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 28,
                              backgroundColor:
                                  Colors.teal.withValues(alpha: .15),
                              child: const Icon(
                                Icons.chat_rounded,
                                color: Colors.teal,
                                size: 30,
                              ),
                            ),
                            const SizedBox(
                              width: 18,
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        "المحادثات",
                                        style: TextStyle(
                                          color: onSurface,
                                          fontSize: 18,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      const SizedBox(
                                        width: 8,
                                      ),
                                      if (unreadCount > 0)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Colors.red,
                                            borderRadius:
                                                BorderRadius.circular(12),
                                          ),
                                          child: Text(
                                            unreadCount.toString(),
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontWeight: FontWeight.bold,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(
                                    height: 5,
                                  ),
                                  Text(
                                    "محادثات المستخدمين",
                                    style: TextStyle(
                                      color: onSurface.withValues(alpha: 0.60),
                                      fontSize: 14,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              Icons.arrow_forward_ios,
                              color: onSurface.withValues(alpha: 0.38),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
            adminButton(
              context,
              icon: Icons.send_rounded,
              title: "إرسال إشعار جديد",
              subtitle: "إرسال تنبيه للمستخدمين",
              color: Colors.amber,
              page: const SendNotificationScreen(),
            ),
            adminButton(
              context,
              icon: Icons.campaign_rounded,
              title: "إدارة البنرات",
              subtitle: "إضافة وتعديل البنرات الإعلانية",
              color: Colors.deepOrange,
              page: const BannerManagementScreen(),
            ),
            adminButton(context,
                icon: Icons.campaign_outlined,
                title: "بنرات الحجوزات",
                subtitle: "إدارة إعلانات صفحة الحجوزات",
                color: Colors.deepOrange,
                page: const BannerManagementScreen(
                    placement: BannerPlacement.bookings)),
            adminButton(
              context,
              icon: Icons.settings_rounded,
              title: "الإعدادات",
              subtitle: "إعدادات التطبيق",
              color: Colors.purple,
              page: const SettingsScreen(),
            ),
            adminButton(
              context,
              icon: Icons.system_update_rounded,
              title: "تحديثات التطبيق",
              subtitle: "إدارة الإصدارات وتنبيه المستخدمين بالتحديث",
              color: const Color(0xffC5A16B),
              page: const AppUpdatesManagementScreen(),
            ),
          ],
        ),
      ),
    );
  }

  Widget adminButton(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required Color color,
    required Widget page,
    int badgeCount = 0,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final onSurface = isDark ? Colors.white : const Color(0xFF0F172A);
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      child: Material(
        color: isDark ? const Color(0xff1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => page,
              ),
            );
          },
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 28,
                  backgroundColor: color.withValues(alpha: .15),
                  child: Icon(
                    icon,
                    color: color,
                    size: 30,
                  ),
                ),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          color: onSurface,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        subtitle,
                        style: TextStyle(
                          color: onSurface.withValues(alpha: 0.60),
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (badgeCount > 0) ...[
                      Container(
                        constraints: const BoxConstraints(
                          minWidth: 26,
                          minHeight: 26,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: Colors.red,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          badgeCount > 99 ? "99+" : badgeCount.toString(),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Icon(
                      Icons.arrow_forward_ios,
                      color: onSurface.withValues(alpha: 0.38),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
