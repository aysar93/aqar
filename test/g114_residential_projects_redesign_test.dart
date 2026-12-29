import 'package:aqar/residential_projects/models/rp_models.dart';
import 'package:aqar/residential_projects/screens/rp_admin_dashboard_screen.dart';
import 'package:aqar/residential_projects/screens/rp_projects_list_screen.dart';
import 'package:aqar/residential_projects/services/rp_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const sampleProject = RpProject(
    projectId: 'p_1',
    name: 'مجمع النور السكني',
    city: 'الرمادي',
    area: 'التأميم',
    startingPrice: 120000000,
    priceApproved: true,
    status: 'published',
    isVisible: true,
    availableUnitsCount: 8,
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
          reason: 'Colored icon detected: ${icon.icon} color=$c',
        );
      }
    }
  }

  testWidgets('G114 Admin Dashboard uses vertical grouped hamburger drawer (no horizontal ChoiceChip bar) & saves full project', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    Map<String, dynamic>? savedPayload;
    final mockService = RpService(callOverride: (name, data) async {
      if (name == 'rpSaveProject') {
        savedPayload = Map<String, dynamic>.from(data);
        return {'projectId': 'p_new'};
      }
      return {'metrics': {}, 'projects': []};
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

    // No horizontal ChoiceChip bar!
    expect(find.byType(ChoiceChip), findsNothing);
    assertAllIconsNeutralGray(tester);

    // Open hamburger drawer & verify grouped vertical sections
    await tester.tap(find.byTooltip('قائمة الأقسام'));
    await tester.pumpAndSettle();
    expect(find.text('أقسام المشاريع السكنية'), findsOneWidget);
    expect(find.text('نظرة عامة'), findsOneWidget);
    expect(find.text('إدارة المشاريع'), findsWidgets);
    await tester.tap(find.text('إدارة المشاريع').last);
    await tester.pumpAndSettle();
    expect(find.text('مجمع النور السكني'), findsOneWidget);

    // Office-style Create Project form
    await tester.tap(find.byTooltip('إنشاء مشروع'));
    await tester.pumpAndSettle();
    expect(find.text('إضافة مجمع سكني'), findsOneWidget);
    final editScroll = find.byType(Scrollable).first;
    await tester.enterText(
        find.widgetWithText(TextFormField, 'اسم المجمع بالعربية *'), 'مجمع الأمل');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'وصف تفصيلي للمجمع'),
        'وصف تجريبي متكامل');
    await tester.scrollUntilVisible(
        find.widgetWithText(TextFormField, 'المنطقة'), 250,
        scrollable: editScroll);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'المنطقة'), 'الفلوجة');
    await tester.scrollUntilVisible(
        find.widgetWithText(TextFormField, 'السعر الابتدائي المرجعي (د.ع)'), 250,
        scrollable: editScroll);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'السعر الابتدائي المرجعي (د.ع)'),
        '85000000');
    await tester.tap(find.byTooltip('حفظ التعديلات'));
    await tester.pumpAndSettle();

    expect(savedPayload, isNotNull);
    expect(savedPayload!['name'], 'مجمع الأمل');
    expect(savedPayload!['area'], 'الفلوجة');
    expect(savedPayload!['startingPrice'], 85000000.0);
    expect(savedPayload!['description'], 'وصف تجريبي متكامل');
    expect(savedPayload!['status'], 'draft');
  });

  testWidgets('G114 Projects List distinguishes Empty State vs Filter No-Match on 360px & 768px', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final mockService = RpService(callOverride: (_, __) async => {});

    // Empty state
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: RpProjectsListScreen(
          service: mockService,
          initialProjects: const [],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('لا توجد مشاريع سكنية منشورة حالياً'), findsOneWidget);
    expect(find.text('تحديث القائمة'), findsOneWidget);
    expect(find.text('استكشاف العقارات الأخرى'), findsOneWidget);
    assertAllIconsNeutralGray(tester);

    // Filter no-match state
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.light(),
        home: RpProjectsListScreen(
          key: const ValueKey('populated'),
          service: mockService,
          initialProjects: const [sampleProject],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('مجمع النور السكني'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'غير موجود');
    await tester.pumpAndSettle();
    expect(find.text('لا توجد مشاريع مطابقة للبحث أو الفلاتر'), findsOneWidget);
    await tester.tap(find.text('مسح الفلاتر'));
    await tester.pumpAndSettle();
    expect(find.text('مجمع النور السكني'), findsOneWidget);

    // Tablet 768x1024
    tester.view.physicalSize = const Size(768, 1024);
    await tester.pumpAndSettle();
    expect(find.text('مجمع النور السكني'), findsOneWidget);
    assertAllIconsNeutralGray(tester);
  });
}
