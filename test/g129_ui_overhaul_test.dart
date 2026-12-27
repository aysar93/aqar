import 'package:aqar/residential_projects/models/rp_models.dart';
import 'package:aqar/residential_projects/screens/rp_complex_edit_screen.dart';
import 'package:aqar/residential_projects/services/rp_service.dart';
import 'package:aqar/residential_projects/widgets/rp_design_system.dart';
import 'package:aqar/residential_projects/widgets/rp_unified_media_manager.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('G129 RpProject keeps logoUrl, homeImageUrl, and coverImageUrl independent', () {
    final p = RpProject.fromMap({
      'projectId': 'p_g129',
      'name': 'مجمع النور السكني المتكامل',
      'logoUrl': 'https://example.com/logo.png',
      'homeImageUrl': 'https://example.com/home.png',
      'coverImageUrl': 'https://example.com/cover.png',
    });
    expect(p.logoUrl, 'https://example.com/logo.png');
    expect(p.homeImageUrl, 'https://example.com/home.png');
    expect(p.coverImageUrl, 'https://example.com/cover.png');
  });

  testWidgets('G129 RpBackButton uses direction-aware arrow_back_rounded in RTL', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: RpBackButton(),
          ),
        ),
      ),
    );
    final iconFinder = find.byIcon(Icons.arrow_back_rounded);
    expect(iconFinder, findsOneWidget);
    expect(Icons.arrow_back_rounded.matchTextDirection, isTrue);
  });

  testWidgets('G129 RpComplexIdentitySection & RpUnifiedMediaManager render without overflow on 360/390/428/768 Light & Dark', (tester) async {
    for (final width in [360.0, 390.0, 428.0, 768.0]) {
      for (final brightness in [Brightness.light, Brightness.dark]) {
        await tester.binding.setSurfaceSize(Size(width, 844));
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness),
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      RpComplexIdentitySection(
                        logoUrl: '',
                        homeImageUrl: '',
                        coverImageUrl: '',
                        isUploading: false,
                        onPickLogo: () {},
                        onRemoveLogo: () {},
                        onPickHomeImage: () {},
                        onRemoveHomeImage: () {},
                        onPickCoverImage: () {},
                        onRemoveCoverImage: () {},
                      ),
                      RpUnifiedMediaManager(
                        projectId: 'p_test',
                        images: const [],
                        videos: const [],
                        coverImageUrl: '',
                        onImagesChanged: (_) {},
                        onVideosChanged: (_) {},
                        onSetCoverImage: (_) {},
                        onConfirmDelete: (_) async => true,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('هوية وصور المجمع'), findsOneWidget);
        expect(find.text('شعار المجمع'), findsOneWidget);
        expect(find.text('صورة الصفحة الرئيسية'), findsOneWidget);
        expect(find.text('صورة الغلاف'), findsOneWidget);
        expect(find.text('إضافة الصور والفيديوهات'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    }
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('G129 RpComplexEditScreen renders unified media section and long Arabic+English text without overflow', (tester) async {
    final service = RpService(
      callOverride: (name, data) async => {'ok': true},
    );

    const project = RpProject(
      projectId: 'p_long',
      name: 'مجمع النخيل السكني الاستثماري الكبير في الأنبار - المرحلة الأولى 2027',
      nameEn: 'Al-Nakheel Residential Complex Phase 1',
      description: 'وصف تفصيلي طويل باللغة العربية مع أرقام 123456789 ومساحة 45,000 متر مربع.',
      city: 'الرمادي',
    );

    await tester.binding.setSurfaceSize(const Size(360, 800));
    await tester.pumpWidget(
      MaterialApp(
        home: RpComplexEditScreen(service: service, project: project),
      ),
    );
    await tester.pump();
    expect(find.text('هوية وصور المجمع'), findsOneWidget);
    expect(find.text('إضافة الصور والفيديوهات'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(null);
  });
}
