import 'package:aqar/residential_projects/models/rp_models.dart';
import 'package:aqar/residential_projects/screens/rp_complex_edit_screen.dart';
import 'package:aqar/residential_projects/screens/rp_projects_list_screen.dart';
import 'package:aqar/residential_projects/services/rp_service.dart';
import 'package:aqar/residential_projects/widgets/rp_admin_sections_views.dart';
import 'package:aqar/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final sampleProjects = [
    const RpProject(
      projectId: 'p_g122_1',
      name: 'المجمع الملكي رويال ستي',
      city: 'الأنبار',
      area: 'الرمادي',
      constructionStatus: 'completed',
      availableUnitsCount: 8,
      startingPrice: 240000000,
      status: 'published',
      isVisible: true,
      mediaUrls: [
        'https://example.com/a.jpg',
        'https://example.com/b.jpg',
      ],
    ),
  ];

  testWidgets(
      'G122 Projects List shows reference section header and carousel arrows without overflow',
      (tester) async {
    final service = RpService(callOverride: (_, __) async => {});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MaterialApp(
        home: RpProjectsListScreen(
          service: service,
          initialProjects: sampleProjects,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('المجمعات السكنية (1)'), findsOneWidget);
    // G143/G146: decorative carousel arrows intentionally removed
    expect(find.byIcon(Icons.chevron_left_rounded), findsNothing);
    expect(find.byIcon(Icons.chevron_right_rounded), findsNothing);
  });

  testWidgets(
      'G122 Admin Requests, Media Overview, and Reports views render and open Request Details dialog cleanly',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final requests = [
      {
        'requestId': 'req_1',
        'requestCode': 'REQ-101',
        'projectId': 'p_g122_1',
        'customerName': 'أحمد علي',
        'customerPhone': '07800000000',
        'status': 'new',
        'notes': 'استفسار عن شقة 3 غرف',
      }
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: RpAdminRequestsView(
              requests: requests,
              projects: sampleProjects,
              cardBg: Colors.white,
              onSendMessage: (_) {},
              onCreateOffer: (_) {},
              onCreateSale: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('REQ-101 · المجمع الملكي رويال ستي'), findsOneWidget);
    await tester.tap(find.text('التفاصيل'));
    await tester.pumpAndSettle();
    expect(find.text('تفاصيل الطلب REQ-101'), findsOneWidget);
    expect(find.text('إرسال رسالة'), findsOneWidget);
    expect(find.text('عرض وساطة'), findsOneWidget);
    expect(find.text('تسجيل بيع'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: RpAdminMediaOverviewView(
              projects: sampleProjects,
              cardBg: Colors.white,
              onEditProject: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('إدارة الوسائط'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: RpAdminReportsAndAuditView(
              title: 'التقارير',
              metrics: const RpDashboardMetrics(totalProjects: 1, publishedProjects: 1),
              projects: sampleProjects,
              requests: requests,
              appointments: const [],
              sales: const [],
              commissions: const [],
              complaints: const [],
              cardBg: Colors.white,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('حالة المشاريع والمخزون'), findsOneWidget);
  });

  testWidgets('G125 RpComplexEditScreen renders in Dark Mode with city Anbar',
      (tester) async {
    final service = RpService(callOverride: (_, __) async => {});
    const proj = RpProject(
      projectId: 'g125_test_proj_pub',
      name: 'G125 TEST PROJECT — مجمع النور السكني',
      nameEn: 'G125 Test Project',
      description: 'وصف تجريبي للمشروع السكني',
      city: 'الأنبار',
      area: 'التأميم',
      projectType: 'residential_complex',
      constructionStatus: 'under_construction',
      completionPercentage: 70,
      totalLandArea: 28000,
      towersCount: 3,
      startingPrice: 130000000,
      coverImageUrl: 'https://example.com/cover.jpg',
      mediaUrls: ['https://example.com/1.jpg'],
      existingAmenities: ['أمن وحراسة', 'مساحات خضراء'],
      status: 'published',
      isVisible: true,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: RpComplexEditScreen(project: proj, service: service),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('تعديل بيانات المجمع'), findsOneWidget);
  });
}
