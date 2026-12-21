import 'package:aqar/analytics/models/analytics_models.dart';
import 'package:aqar/analytics/screens/activity_users_screen.dart';
import 'package:aqar/analytics/screens/analytics_dashboard_screen.dart';
import 'package:aqar/analytics/services/analytics_service.dart';
import 'package:aqar/screens/admin/admin_chat_list_screen.dart';
import 'package:aqar/screens/admin/comments_management_screen.dart';
import 'package:aqar/screens/admin/property_requests/admin_property_request_details_screen.dart';
import 'package:aqar/screens/admin/property_requests/admin_property_requests_screen.dart';
import 'package:aqar/theme/app_theme.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeAnalyticsService implements AnalyticsService {
  @override
  void invalidateSessions() {}

  @override
  void setServerNow(DateTime now) {}

  @override
  Future<AnalyticsSummary> summary(AnalyticsPeriod period) async {
    return const AnalyticsSummary(
      sessions: 128,
      uniqueUsers: 54,
      registeredUsers: 40,
      guests: 14,
      averageDurationSeconds: 185,
      registeredUniqueUsers: 32,
      completedSessions: 95,
    );
  }

  @override
  Future<List<ChartPoint>> chart(AnalyticsPeriod period) async {
    return const [
      ChartPoint('السبت', 12),
      ChartPoint('الأحد', 28),
      ChartPoint('الاثنين', 19),
    ];
  }

  @override
  Future<ActivityPage> activeLast24Hours({
    int limit = 30,
    DateTime? windowEnd,
    DocumentSnapshot<Map<String, dynamic>>? after,
  }) async {
    return ActivityPage(
      users: [
        ActivityUser(
          id: 'u1',
          userId: 'u1',
          displayName: 'أحمد العراقي',
          lastSeen: DateTime(2026, 12, 16, 11, 45),
          isGuest: false,
          platform: 'android',
          provider: 'google.com',
        ),
      ],
      cursor: null,
      hasMore: false,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('G16 — Admin Statistics Light & Dark Mode UI', () {
    testWidgets('AnalyticsDashboardScreen adapts to Light & Dark themes on 320px/360px with zero overflow',
        (tester) async {
      final service = _FakeAnalyticsService();
      for (final width in [320.0, 360.0]) {
        for (final isDark in [false, true]) {
          tester.view.physicalSize = Size(width, 800);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
              home: AnalyticsDashboardScreen(
                service: service,
                onlineCounts: () => Stream.value(7),
                serverNow: () async => DateTime(2026, 12, 16, 12, 0),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
          expect(
            scaffold.backgroundColor,
            isDark
                ? AppTheme.darkTheme.scaffoldBackgroundColor
                : AppTheme.lightTheme.scaffoldBackgroundColor,
          );
          expect(find.text('إحصائيات النشاط'), findsOneWidget);
          expect(find.text('128'), findsOneWidget);
          expect(find.text('7'), findsOneWidget);

          final statText = tester.widget<Text>(find.text('128'));
          expect(
            statText.style?.color,
            isDark ? AppTheme.textDark : AppTheme.lightTextDark,
          );
          expect(tester.takeException(), isNull);
        }
      }
    });

    testWidgets('ActivityUsersScreen adapts to Light & Dark themes cleanly',
        (tester) async {
      final service = _FakeAnalyticsService();
      for (final isDark in [false, true]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
            home: ActivityUsersScreen(
              service: service,
              serverNow: () async => DateTime(2026, 12, 16, 12, 0),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
        expect(
          scaffold.backgroundColor,
          isDark
              ? AppTheme.darkTheme.scaffoldBackgroundColor
              : AppTheme.lightTheme.scaffoldBackgroundColor,
        );
        expect(find.text('أحمد العراقي'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  });

  group('G23-F — Secondary Admin Screens Light & Dark Mode + RTL + 320px UI', () {
    testWidgets(
        'AdminPropertyRequestsScreen, AdminChatListScreen, CommentsManagementScreen render in Light/Dark without overflow or dark hardcoding',
        (tester) async {
      for (final isDark in [false, true]) {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        // 1. AdminPropertyRequestsScreen
        final reqErrorStream =
            Stream<QuerySnapshot<Map<String, dynamic>>>.error(
          StateError('test_offline'),
        ).asBroadcastStream();
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
            home: AdminPropertyRequestsScreen(
              testIsAdmin: true,
              testRequestsStream: reqErrorStream,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final reqScaffold = tester.widget<Scaffold>(find.byType(Scaffold));
        expect(
          reqScaffold.backgroundColor,
          isDark ? const Color(0xff0F172A) : const Color(0xFFF8FAFC),
        );
        expect(find.text('طلبات العقارات'), findsOneWidget);
        expect(find.text('قيد المراجعة'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // 2. AdminChatListScreen
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
            home: AdminChatListScreen(
              testChatsStream: Stream<QuerySnapshot<Map<String, dynamic>>>.error(
                StateError('test_offline'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final chatScaffold = tester.widget<Scaffold>(find.byType(Scaffold));
        expect(
          chatScaffold.backgroundColor,
          isDark ? const Color(0xff0F172A) : const Color(0xFFF8FAFC),
        );
        expect(find.text('المحادثات'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // 3. CommentsManagementScreen
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
            home: CommentsManagementScreen(
              testCommentsStream: Stream<QuerySnapshot<Map<String, dynamic>>>.error(
                StateError('test_offline'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final commScaffold = tester.widget<Scaffold>(find.byType(Scaffold));
        expect(
          commScaffold.backgroundColor,
          isDark ? const Color(0xff0F172A) : const Color(0xFFF8FAFC),
        );
        expect(find.text('إدارة التعليقات'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets(
        'G24 — AdminPropertyRequestDetailsScreen adapts to Light & Dark modes across 320/360/390px RTL cleanly',
        (tester) async {
      final sampleData = <String, dynamic>{
        'status': 'pending',
        'requestType': 'شراء',
        'propertyType': 'بيت',
        'city': 'الرمادي',
        'district': 'حي المعلمين مقابل المسجد الكبير',
        'landmark': 'قرب الشارع العام العريض في وسط المدينة',
        'minArea': 200,
        'maxArea': 350,
        'minPrice': 150000000,
        'maxPrice': 220000000,
        'rooms': 4,
        'bathrooms': 3,
        'phone': '07801234567',
        'whatsapp': '07801234567',
        'description': 'مطلوب بيت حديث البناء قريب من جميع الخدمات والمدارس.',
        'publisherName': 'أحمد العراقي للمقاولات والاستثمار',
        'publisherEmail': 'buyer.long.email@example.invalid',
        'publisherUid': 'uid_buyer_001',
      };

      for (final size in const [
        Size(320, 640),
        Size(360, 800),
        Size(390, 844),
      ]) {
        for (final isDark in [false, true]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
              home: AdminPropertyRequestDetailsScreen(
                requestId: 'req_g24_details_1',
                initialData: sampleData,
                testIsAdmin: true,
              ),
            ),
          );
          await tester.pumpAndSettle();

          final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
          expect(
            scaffold.backgroundColor,
            isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
          );
          expect(find.text('تفاصيل الطلب'), findsOneWidget);
          expect(find.text('موافق'), findsNothing); // exact label is موافقة ونشر
          expect(find.text('موافقة ونشر'), findsOneWidget);
          expect(find.text('رفض'), findsOneWidget);

          final titleText = tester.widget<Text>(find.text('تفاصيل الطلب'));
          expect(
            titleText.style?.color,
            isDark ? Colors.white : const Color(0xFF0F172A),
          );
          expect(tester.takeException(), isNull);
        }
      }
    });
  });
}
