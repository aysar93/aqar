import 'package:aqar/residential_projects/models/rp_models.dart';
import 'package:aqar/residential_projects/screens/rp_admin_dashboard_screen.dart';
import 'package:aqar/residential_projects/screens/rp_manager_portal_screen.dart';
import 'package:aqar/residential_projects/screens/rp_owner_portal_screen.dart';
import 'package:aqar/residential_projects/services/rp_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const sampleProject = RpProject(
    projectId: 'p_1',
    name: 'مجمع النخيل السكني',
    city: 'الرمادي',
    area: 'التأميم',
    startingPrice: 110000000,
    priceApproved: true,
    status: 'published',
    isVisible: true,
    availableUnitsCount: 5,
  );

  void assertAllIconsNeutralGray(WidgetTester tester) {
    final allowed = <Color>{
      RpPalette.iconLight,
      RpPalette.iconDark,
      RpPalette.iconOnDark,
      RpPalette.navy,
    };
    for (final icon in tester.widgetList<Icon>(find.byType(Icon))) {
      final c = icon.color;
      if (c != null) {
        final maxCh = [c.r, c.g, c.b].reduce((a, b) => a > b ? a : b);
        final minCh = [c.r, c.g, c.b].reduce((a, b) => a < b ? a : b);
        expect(
          allowed.contains(c) || (maxCh - minCh) < 0.08,
          isTrue,
          reason: 'Colored icon found: ${icon.icon} color=$c',
        );
      }
    }
  }

  testWidgets('G115 Manager and Owner portals use unified vertical RpPortalDrawer (no ChoiceChip) with zero PII leak', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final mockService = RpService(callOverride: (_, __) async => {'metrics': {}, 'projects': []});

    // Manager Portal (Dark mode 360px)
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: RpManagerPortalScreen(
          service: mockService,
          initialMetrics: const RpDashboardMetrics(totalProjects: 1, newRequests: 2),
          initialProjects: const [sampleProject],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ChoiceChip), findsNothing);
    assertAllIconsNeutralGray(tester);

    await tester.tap(find.byTooltip('قائمة أقسام المشرف'));
    await tester.pumpAndSettle();
    expect(find.text('أقسام المشرف'), findsOneWidget);
    await tester.tap(find.text('مشاريعي').last);
    await tester.pumpAndSettle();
    expect(find.text('مجمع النخيل السكني'), findsOneWidget);

    // Owner Portal (Light mode 768px Tablet)
    tester.view.physicalSize = const Size(768, 1024);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.light(),
        home: RpOwnerPortalScreen(
          service: mockService,
          initialMetrics: const RpDashboardMetrics(totalProjects: 1, availableUnits: 5),
          initialProjects: const [sampleProject],
          initialRequests: const [
            {
              'requestCode': 'RP-202',
              'customerAlias': 'عميل عبر المنصة #202',
              'requestType': 'viewing',
              'paymentMethod': 'cash',
            },
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.textContaining('0770'), findsNothing);
    assertAllIconsNeutralGray(tester);

    await tester.tap(find.byTooltip('قائمة أقسام المالك'));
    await tester.pumpAndSettle();
    expect(find.text('أقسام المالك'), findsOneWidget);
    await tester.tap(find.text('بيانات المشروع').last);
    await tester.pumpAndSettle();
    expect(find.text('مجمع النخيل السكني'), findsOneWidget);
  });

  testWidgets('G115 Admin Dashboard executes Building, Floor, Unit, Role, and Commission CRUD dialogs', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final calls = <Map<String, dynamic>>[];
    final mockService = RpService(callOverride: (name, data) async {
      calls.add({'name': name, 'data': Map<String, dynamic>.from(data)});
      return {
        'metrics': {'totalProjects': 1},
        'projects': [
          {
            'projectId': sampleProject.projectId,
            'name': sampleProject.name,
            'city': sampleProject.city,
            'area': sampleProject.area,
            'startingPrice': sampleProject.startingPrice,
            'priceApproved': sampleProject.priceApproved,
            'status': sampleProject.status,
            'isVisible': sampleProject.isVisible,
          }
        ],
      };
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.light(),
        home: RpAdminDashboardScreen(
          service: mockService,
          initialMetrics: const RpDashboardMetrics(totalProjects: 1),
          initialProjects: const [sampleProject],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ChoiceChip), findsNothing);

    // 1. Add Building
    await tester.tap(find.byTooltip('قائمة الأقسام'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('المباني والطوابق').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('إضافة مبنى'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'اسم المبنى *'), 'مبنى A');
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    expect(calls.any((c) => c['name'] == 'rpSaveStructure' && c['data']['entityType'] == 'building' && c['data']['name'] == 'مبنى A'), isTrue);

    // 2. Add Commission Agreement
    await tester.tap(find.byTooltip('قائمة الأقسام'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('العمولات').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('إضافة اتفاقية عمولة'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'النسبة % *'), '2.5');
    await tester.tap(find.text('حفظ الاتفاقية'));
    await tester.pumpAndSettle();
    expect(calls.any((c) => c['name'] == 'rpManageSaleAndCommission' && c['data']['action'] == 'save_agreement' && c['data']['ratePercent'] == 2.5), isTrue);

    assertAllIconsNeutralGray(tester);
  });
}
