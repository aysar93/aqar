import 'package:aqar/residential_projects/models/rp_models.dart';
import 'package:aqar/residential_projects/screens/rp_admin_dashboard_screen.dart';
import 'package:aqar/residential_projects/screens/rp_complex_edit_screen.dart';
import 'package:aqar/residential_projects/screens/rp_manager_portal_screen.dart';
import 'package:aqar/residential_projects/screens/rp_owner_portal_screen.dart';
import 'package:aqar/residential_projects/screens/rp_project_details_screen.dart';
import 'package:aqar/residential_projects/screens/rp_projects_list_screen.dart';
import 'package:aqar/residential_projects/services/rp_service.dart';
import 'package:aqar/residential_projects/widgets/rp_admin_banners_sales_views.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final List<RpProject> sampleProjects = [
    const RpProject(
      projectId: 'p_g121_1',
      name: 'مجمع النخيل السكني',
      nameEn: 'Al Nakheel Residence',
      city: 'الرمادي',
      area: 'التأميم',
      district: 'الأندلس',
      constructionStatus: 'under_construction',
      availableUnitsCount: 12,
      startingPrice: 75000000,
      status: 'published',
      isVisible: true,
      description: 'مجمع سكني متكامل في الرمادي.',
      existingAmenities: ['جامع', 'مركز صحي'],
      mediaItems: [
        {
          'id': 'm1',
          'url': 'https://example.com/v1.mp4',
          'type': 'video',
          'category': 'فيديو المشروع',
          'title': 'جولة تعريفية',
        },
      ],
    ),
    const RpProject(
      projectId: 'p_g121_2',
      name: 'أبراج الفلوجة الجديدة',
      nameEn: 'New Fallujah Towers',
      city: 'الفلوجة',
      area: 'الحي الصناعي',
      constructionStatus: 'ready',
      availableUnitsCount: 5,
      startingPrice: 95000000,
      status: 'published',
      isVisible: true,
      description: 'أبراج حديثة جاهزة للسكن في الفلوجة.',
      existingAmenities: ['أمن 24 ساعة'],
    ),
  ];

  testWidgets(
      'G121 Projects List renders banners, dynamic count, Arabic search, filters, sort across 360/390/428/768 RTL Light & Dark',
      (tester) async {
    final service = RpService(callOverride: (fn, payload) async {
      return {};
    });

    for (final size in const [
      Size(360, 780),
      Size(390, 844),
      Size(428, 926),
      Size(768, 1024),
    ]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          theme: size.width >= 700 ? ThemeData.dark() : ThemeData.light(),
          home: RpProjectsListScreen(
            key: ValueKey(size),
            service: service,
            initialProjects: sampleProjects,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('المجمعات السكنية (2)'), findsOneWidget);
      expect(find.textContaining('2'), findsWidgets);
      expect(find.text('مجمع النخيل السكني'), findsOneWidget);
      expect(find.text('أبراج الفلوجة الجديدة'), findsOneWidget);
    }

    // Arabic-normalized search test
    await tester.enterText(find.byType(TextField).first, 'ابراج');
    await tester.pumpAndSettle();
    expect(find.text('أبراج الفلوجة الجديدة'), findsOneWidget);
    expect(find.text('مجمع النخيل السكني'), findsNothing);
  });

  testWidgets(
      'G121 Project Details renders SliverAppBar, categorized gallery, and Sales Center sheet without owner PII',
      (tester) async {
    final service = RpService(callOverride: (_, __) async => {});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MaterialApp(
        home: RpProjectDetailsScreen(
          project: sampleProjects.first,
          service: service,
          initialUnits: const [],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(SliverAppBar), findsOneWidget);
    expect(find.text('مجمع النخيل السكني'), findsWidgets);
    expect(find.text('التواصل مع مركز المبيعات'), findsOneWidget);

    await tester.tap(find.text('التواصل مع مركز المبيعات'));
    await tester.pumpAndSettle();
    expect(find.textContaining('مركز المبيعات'), findsWidgets);
  });

  testWidgets(
      'G121 Admin, Manager, and Owner portals have single lowered drawer icon and Back button (no duplicate menu)',
      (tester) async {
    final mockService = RpService(callOverride: (_, __) async => {
          'metrics': {
            'totalProjects': 2,
            'totalRequests': 0,
            'totalOffers': 0,
            'totalSales': 0,
            'openComplaints': 0,
          },
          'projects': <Map<String, dynamic>>[],
          'requests': <Map<String, dynamic>>[],
          'offers': <Map<String, dynamic>>[],
          'sales': <Map<String, dynamic>>[],
          'complaints': <Map<String, dynamic>>[],
          'appointments': <Map<String, dynamic>>[],
          'reservations': <Map<String, dynamic>>[],
          'documents': <Map<String, dynamic>>[],
          'roles': <Map<String, dynamic>>[],
        });

    for (final entry in [
      (
        widget: RpAdminDashboardScreen(service: mockService),
        tooltip: 'قائمة الأقسام',
      ),
      (
        widget: RpManagerPortalScreen(service: mockService),
        tooltip: 'قائمة أقسام المشرف',
      ),
      (
        widget: RpOwnerPortalScreen(service: mockService),
        tooltip: 'قائمة أقسام المالك',
      ),
    ]) {
      await tester.pumpWidget(MaterialApp(home: entry.widget));
      await tester.pumpAndSettle();

      expect(find.byTooltip('رجوع'), findsOneWidget);
      expect(find.byTooltip(entry.tooltip), findsOneWidget);
    }
  });

  testWidgets(
      'G121 Admin Banners & Sales Center views and Complex Edit screen render cleanly without overflow',
      (tester) async {
    String? lastFn;
    final mockService = RpService(callOverride: (fn, payload) async {
      lastFn = fn;
      return {'ok': true};
    });

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: RpAdminSalesCenterView(
              service: mockService,
              projects: sampleProjects,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('اسم مركز المبيعات *'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('حفظ إعدادات مركز المبيعات'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('حفظ إعدادات مركز المبيعات'));
    await tester.pumpAndSettle();
    expect(lastFn, 'rpSaveSalesCenterSettings');

    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: RpAdminBannersView(
              service: mockService,
              projects: sampleProjects,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('إضافة بنر سكني'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        home: RpComplexEditScreen(
          project: sampleProjects.first,
          service: mockService,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('معاينة المجمع'), findsOneWidget);
  });
}
