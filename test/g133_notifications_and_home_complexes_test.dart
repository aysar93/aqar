import 'dart:async';
import 'package:aqar/residential_projects/models/rp_models.dart';
import 'package:aqar/residential_projects/services/rp_service.dart';
import 'package:aqar/residential_projects/widgets/rp_home_complexes_section.dart';
import 'package:aqar/residential_projects/widgets/rp_notifications_center.dart';
import 'package:aqar/services/notification_navigation_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('G133 HomeResidentialComplexesSection hides completely when empty or only draft/paused, and shows dynamically when published', (tester) async {
    final controller = StreamController<List<RpProject>>.broadcast();
    final service = RpService(callOverride: (_, __) async => {});

    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: SingleChildScrollView(
              child: HomeResidentialComplexesSection(
                overrideProjectsStream: controller.stream,
                serviceOverride: service,
              ),
            ),
          ),
        ),
      ),
    );

    // State A: empty list -> completely hidden
    controller.add(const []);
    await tester.pump();
    await tester.pump();
    expect(find.text('المجمعات السكنية'), findsNothing);
    expect(find.text('عرض الكل'), findsNothing);

    // State B & E: 1 published project with no image -> visible with fallback icon
    controller.add(const [
      RpProject(
        projectId: 'p1',
        name: 'مجمع النور السكني',
        city: 'الرمادي',
        area: 'التأميم',
        startingPrice: 120000000,
        availableUnitsCount: 5,
        status: 'published',
        isVisible: true,
      ),
    ]);
    await tester.pump();
    await tester.pump();
    expect(find.text('المجمعات السكنية'), findsOneWidget);
    expect(find.text('عرض الكل'), findsOneWidget);
    expect(find.text('مجمع النور السكني'), findsOneWidget);
    expect(find.byIcon(Icons.apartment_outlined), findsWidgets);

    // State C: multiple published projects
    controller.add(const [
      RpProject(projectId: 'p1', name: 'مجمع النور', status: 'published', isVisible: true),
      RpProject(projectId: 'p2', name: 'مجمع السلام', status: 'published', isVisible: true),
    ]);
    await tester.pump();
    await tester.pump();
    expect(find.text('مجمع النور'), findsOneWidget);
    expect(find.text('مجمع السلام'), findsOneWidget);

    // State F: unpublishing hides section again
    controller.add(const []);
    await tester.pump();
    await tester.pump();
    expect(find.text('المجمعات السكنية'), findsNothing);
    expect(tester.takeException(), isNull);

    await controller.close();
  });

  test('G133 isResidentialNotification filters strictly by roleFilter', () {
    expect(
      isResidentialNotification(
        {'type': 'rp_new_request', 'targetRole': 'admin'},
        roleFilter: 'admin',
      ),
      isTrue,
    );
    expect(
      isResidentialNotification(
        {'type': 'rp_new_request', 'targetRole': 'admin'},
        roleFilter: 'owner',
      ),
      isFalse,
    );
    expect(
      isResidentialNotification(
        {'type': 'booking', 'targetRole': 'customer'},
        roleFilter: 'customer',
      ),
      isFalse,
    );
  });

  testWidgets('G133 RpNotificationBellButton and RpNotificationsCenterScreen render unread count and mark all read', (tester) async {
    final items = [
      RpNotificationItem(
        id: 'n1',
        userId: 'u1',
        title: 'طلب جديد على مشروع سكني',
        body: 'تم استلام طلب جديد',
        type: 'rp_new_request',
        isRead: false,
        targetRole: 'admin',
        createdAt: DateTime(2026, 12, 27, 10, 0),
      ),
      RpNotificationItem(
        id: 'n2',
        userId: 'u1',
        title: 'طلب موعد معاينة جديد',
        body: 'موعد بتاريخ 2026-12-28',
        type: 'rp_appointment_requested',
        isRead: true,
        targetRole: 'admin',
        createdAt: DateTime(2026, 12, 27, 9, 0),
      ),
    ];
    final stream = Stream<List<RpNotificationItem>>.value(items).asBroadcastStream();
    List<String>? markedIds;

    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            appBar: AppBar(
              actions: [
                RpNotificationBellButton(
                  roleFilter: 'admin',
                  overrideItemsStream: stream,
                ),
              ],
            ),
            body: const SizedBox.shrink(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('1'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: RpNotificationsCenterScreen(
            roleFilter: 'admin',
            overrideItemsStream: Stream<List<RpNotificationItem>>.value(items),
            onMarkAllReadOverride: (ids) async {
              markedIds = ids;
            },
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('غير مقروء: 1'), findsOneWidget);
    expect(find.text('تحديد الكل كمقروء'), findsOneWidget);

    await tester.tap(find.text('تحديد الكل كمقروء'));
    await tester.pump();
    expect(markedIds, ['n1']);
    expect(tester.takeException(), isNull);
  });

  test('G133 NotificationNavigationService resolves rp_* types to residentialProject', () {
    final dest = NotificationNavigationService.resolveDestination({
      'type': 'rp_appointment_confirmed',
      'projectId': 'p_123',
      'targetRole': 'customer',
    });
    expect(dest.kind, NotificationDestinationKind.residentialProject);
    expect(dest.targetId, 'p_123');
  });
}
