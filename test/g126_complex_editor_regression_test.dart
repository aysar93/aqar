import 'package:aqar/residential_projects/models/rp_models.dart';
import 'package:aqar/residential_projects/screens/rp_complex_edit_screen.dart';
import 'package:aqar/residential_projects/services/rp_service.dart';
import 'package:aqar/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
      'G126 RpComplexEditScreen add mode renders cleanly with AppTheme Light/Dark across 360/390/428/768',
      (tester) async {
    final service = RpService(callOverride: (_, __) async => {'ok': true});
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final width in [360.0, 390.0, 428.0, 768.0]) {
      for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: RpComplexEditScreen(project: null, service: service),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('إضافة مجمع سكني'), findsOneWidget);
        expect(find.text('أولاً: المعلومات الأساسية'), findsOneWidget);
        expect(find.text('حفظ التعديلات'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets(
      'G126 RpComplexEditScreen handles legacy/unknown dropdown values and saves sanitized payload',
      (tester) async {
    Map<String, dynamic>? savedPayload;
    final service = RpService(callOverride: (fn, payload) async {
      if (fn == 'rpSaveProject') {
        savedPayload = Map<String, dynamic>.from(payload);
      }
      return {'ok': true, 'projectId': 'g126_legacy_1'};
    });

    const legacyProj = RpProject(
      projectId: 'g126_legacy_1',
      name: 'مجمع قديم ببيانات ناقصة',
      city: 'مدينة_غير_معروفة',
      projectType: 'unknown_type',
      constructionStatus: 'legacy_status',
      status: 'legacy_pub',
    );
    const metrics = RpDashboardMetrics(
      totalProjects: 2,
      publishedProjects: 1,
      buildings: 1,
      floors: 4,
      units: 2,
      availableUnits: 1,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: Builder(
            builder: (ctx) => Center(
              child: ElevatedButton(
                onPressed: () {
                  Navigator.push(
                    ctx,
                    MaterialPageRoute(
                      builder: (_) => RpComplexEditScreen(
                        project: legacyProj,
                        metrics: metrics,
                        service: service,
                      ),
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('تعديل بيانات المجمع'), findsOneWidget);
    expect(find.text('إحصائيات قاعدة البيانات الحية'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byTooltip('حفظ التعديلات'));
    await tester.pumpAndSettle();
    expect(savedPayload, isNotNull);
    expect(savedPayload!['projectId'], 'g126_legacy_1');
    expect(savedPayload!['city'], 'الرمادي');
    expect(savedPayload!['projectType'], 'residential_complex');
    expect(savedPayload!['constructionStatus'], 'under_construction');
    expect(savedPayload!['status'], 'draft');
  });
}
