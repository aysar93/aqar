import 'package:aqar/residential_projects/models/rp_models.dart';
import 'package:aqar/residential_projects/screens/rp_admin_dashboard_screen.dart';
import 'package:aqar/residential_projects/screens/rp_appointments_screens.dart';
import 'package:aqar/residential_projects/screens/rp_manager_portal_screen.dart';
import 'package:aqar/residential_projects/screens/rp_owner_portal_screen.dart';
import 'package:aqar/residential_projects/screens/rp_project_details_screen.dart';
import 'package:aqar/residential_projects/screens/rp_projects_list_screen.dart';
import 'package:aqar/residential_projects/services/rp_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const sampleProject = RpProject(
    projectId: 'p_1',
    name: 'مجمع الأنبار السكني',
    city: 'الرمادي',
    area: 'التأميم',
    description: 'مشروع سكني متكامل عبر وساطة عقارات الأنبار.',
    startingPrice: 95000000,
    priceApproved: true,
    legalDocsVerified: true,
    existingAmenities: ['أمن 24 ساعة', 'كهرباء مستقرة'],
    plannedAmenities: ['مدرسة دولية', 'حديقة مركزية'],
    status: 'published',
    isVisible: true,
    availableUnitsCount: 12,
  );

  const sampleMetrics = RpDashboardMetrics(
    totalProjects: 3,
    publishedProjects: 2,
    units: 40,
    availableUnits: 12,
    reservedUnits: 8,
    soldUnits: 20,
    newRequests: 5,
    dueCommissions: 4500000,
  );

  test('G59 RpContactGuard blocks phone/email/WhatsApp leakage on client', () {
    expect(RpContactGuard.containsContactLeakage('شقة 120 متر'), isFalse);
    expect(RpContactGuard.containsContactLeakage('رقمي 07701234567'), isTrue);
    expect(RpContactGuard.containsContactLeakage('٠٧٨٠٩٨٧٦٥٤٣'), isTrue);
    expect(RpContactGuard.containsContactLeakage('a@b.com'), isTrue);
    expect(RpContactGuard.containsContactLeakage('https://wa.me/964770'), isTrue);
  });

  testWidgets(
      'G59 Customer List, 9-Tab Details (Existing vs Planned Amenities), Admin, Manager, and Owner Portals render cleanly in RTL Light & Dark on 360px without overflow or Owner PII',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final mockService = RpService(callOverride: (name, data) async {
      if (name == 'rpSubmitMediationRequest') {
        return {'requestId': 'r1', 'requestCode': 'RP-9999', 'status': 'new'};
      }
      return {};
    });

    // 1. Customer List (Light Mode)
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.light(),
        home: RpProjectsListScreen(
          service: mockService,
          initialProjects: const [sampleProject],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('المشاريع السكنية'), findsOneWidget);
    expect(find.text('مجمع الأنبار السكني'), findsOneWidget);

    // 2. Customer 9-Tab Details (Dark Mode) — verifies Existing vs Planned Amenities separation
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: RpProjectDetailsScreen(
          project: sampleProject,
          service: mockService,
          initialUnits: const [
            RpUnit(
              unitId: 'u1',
              projectId: 'p_1',
              buildingId: 'b1',
              floorId: 'f1',
              unitNumber: 'A-101',
              grossArea: 140,
              bedrooms: 3,
              price: 95000000,
              status: 'available',
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('المرافق والخدمات'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('المرافق والخدمات'));
    await tester.pumpAndSettle();
    expect(find.text('المرافق المتوفرة فعلياً'), findsOneWidget);
    expect(find.text('المرافق المخطط لها مستقبلاً'), findsOneWidget);
    expect(find.text('أمن 24 ساعة'), findsOneWidget);
    expect(find.text('مدرسة دولية'), findsOneWidget);

    // 3. Admin Dashboard (17 sections + real KPIs)
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.light(),
        home: RpAdminDashboardScreen(
          service: mockService,
          initialMetrics: sampleMetrics,
          initialProjects: const [sampleProject],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('إدارة المشاريع السكنية'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('4500000'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('4500000'), findsOneWidget);

    // 4. Manager Portal (15 sections, no final sale/commission override)
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: RpManagerPortalScreen(
          service: mockService,
          initialMetrics: sampleMetrics,
          initialProjects: const [sampleProject],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('بوابة مشرف المشاريع السكنية'), findsOneWidget);

    // 5. Owner Portal — strictly ZERO customer phone/PII
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.light(),
        home: RpOwnerPortalScreen(
          service: mockService,
          initialMetrics: sampleMetrics,
          initialProjects: const [sampleProject],
          initialRequests: const [
            {
              'requestCode': 'RP-1001',
              'customerAlias': 'عميل #1001',
              'requestType': 'buy',
              'paymentMethod': 'cash',
            },
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('بوابة مالك المشروع السكني'), findsOneWidget);
    expect(find.textContaining('عميل #1001'), findsOneWidget);
    expect(find.textContaining('0770'), findsNothing);
  });

  testWidgets(
      'G61 Calendar Appointment Booking, Customer My Appointments & Strict Neutral-Gray Icons Audit (RTL Light/Dark 360px)',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final allowedNeutralGrays = <Color>{
      RpPalette.iconLight,
      RpPalette.iconDark,
      RpPalette.iconOnDark,
    };

    void assertAllIconsNeutralGray() {
      final icons = tester.widgetList<Icon>(find.byType(Icon));
      for (final icon in icons) {
        final c = icon.color;
        if (c != null) {
          final isAllowed = allowedNeutralGrays.contains(c);
          final maxCh = [c.r, c.g, c.b].reduce((a, b) => a > b ? a : b);
          final minCh = [c.r, c.g, c.b].reduce((a, b) => a < b ? a : b);
          final isAchromaticNeutral = (maxCh - minCh) < 0.08;
          expect(
            isAllowed || isAchromaticNeutral,
            isTrue,
            reason:
                'Non-neutral colored icon found: ${icon.icon} with color $c',
          );
        }
      }
    }

    final g61MockService = RpService(callOverride: (_, __) async => {'appointments': []});
    // 1. Request Appointment Calendar Screen (Zero deposit phrasing, RTL, Neutral Gray icons)
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.light(),
        home: RpRequestAppointmentScreen(
          project: sampleProject,
          service: g61MockService,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('طلب موعد معاينة'), findsOneWidget);
    expect(find.textContaining('مجاني بالكامل'), findsWidgets);
    assertAllIconsNeutralGray();

    // 2. Customer "مواعيدي" screen in Dark mode
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: RpCustomerAppointmentsScreen(
          service: g61MockService,
          initialAppointments: const [
            {
              'appointmentId': 'appt_1',
              'referenceCode': 'APT-001',
              'projectName': 'مجمع الأنبار السكني',
              'status': 'customer_confirmation_pending',
              'alternativeDate': '2026-12-29',
              'alternativeTime': '11:30',
              'appointmentType': 'project_viewing',
            },
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('مواعيدي'), findsOneWidget);
    expect(find.text('قبول الموعد البديل'), findsOneWidget);
    expect(find.text('رفض الموعد البديل'), findsOneWidget);
    assertAllIconsNeutralGray();

    // 3. G62 Admin Appointments Calendar View (Reminder Status + Search + No-Show on 360px & 768px Tablet)
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.light(),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: RpAdminAppointmentsCalendarView(
              service: g61MockService,
              onRefresh: () async {},
              appointments: const [
                {
                  'appointmentId': 'appt_adm_1',
                  'referenceCode': 'APT-777',
                  'projectName': 'مجمع الأنبار السكني',
                  'customerName': 'عميل اختبار',
                  'status': 'confirmed',
                  'confirmedDate': '2026-12-31',
                  'confirmedTime': '11:00',
                  'appointmentType': 'unit_viewing',
                  'reminderStatus': 'sent',
                },
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('التذكير: تم الإرسال'), findsOneWidget);
    expect(find.text('لم يحضر'), findsOneWidget);
    assertAllIconsNeutralGray();

    // Verify clean Tablet layout (768x1024) without overflow
    tester.view.physicalSize = const Size(768, 1024);
    await tester.pumpAndSettle();
    expect(find.text('التذكير: تم الإرسال'), findsOneWidget);
    assertAllIconsNeutralGray();
  });
}
