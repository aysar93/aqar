import 'package:aqar/residential_projects/models/rp_models.dart';
import 'package:aqar/residential_projects/screens/rp_project_details_screen.dart';
import 'package:aqar/residential_projects/services/rp_service.dart';
import 'package:aqar/residential_projects/widgets/rp_crystal_theme.dart';
import 'package:aqar/residential_projects/widgets/rp_unified_media_manager.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('G131 RpAmenitiesGrid renders all 29 amenities without truncation or overflow across 360/390/428/768 Light & Dark', (tester) async {
    expect(RpAmenityCatalog.presets.length, 29);

    for (final width in [360.0, 390.0, 428.0, 768.0]) {
      for (final brightness in [Brightness.light, Brightness.dark]) {
        await tester.binding.setSurfaceSize(Size(width, 900));
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness),
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const RpCrystalSectionHeader(
                        title: 'وسائل الراحة والخدمات',
                        subtitle: 'جميع الخدمات الـ 29',
                        icon: Icons.grid_view_outlined,
                      ),
                      RpAmenitiesGrid(
                        items: RpAmenityCatalog.presets,
                        selectedNames: const {'صالة رياضية للنساء', 'أمن وحراسة'},
                        selectable: true,
                        onToggle: (_) {},
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        for (final item in RpAmenityCatalog.presets) {
          final textFinder = find.text(item.name);
          expect(textFinder, findsOneWidget);
          final textWidget = tester.widget<Text>(textFinder);
          expect(textWidget.maxLines, isNull);
          expect(textWidget.overflow, isNull);
        }
        expect(tester.takeException(), isNull);
      }
    }
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('G131 RpUnifiedMediaManager button "إضافة الصور والفيديوهات" renders full text without ellipsis on 360px', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: RpUnifiedMediaManager(
                projectId: 'p_g131',
                images: const [],
                videos: const [],
                coverImageUrl: '',
                onImagesChanged: (_) {},
                onVideosChanged: (_) {},
                onSetCoverImage: (_) {},
                onConfirmDelete: (_) async => true,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final btnTextFinder = find.text('إضافة الصور والفيديوهات');
    expect(btnTextFinder, findsOneWidget);
    final btnText = tester.widget<Text>(btnTextFinder);
    expect(btnText.overflow, isNull);
    expect(tester.takeException(), isNull);

    await tester.tap(btnTextFinder);
    await tester.pumpAndSettle();
    expect(find.text('الصور'), findsOneWidget);
    expect(find.text('الفيديو (150MB)'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('G131 RpProjectDetailsScreen displays full amenity names with RpCrystalSectionHeader', (tester) async {
    final service = RpService(callOverride: (_, __) async => {});
    const proj = RpProject(
      projectId: 'p_details_g131',
      name: 'مجمع النور G131',
      city: 'الأنبار',
      area: 'الرمادي',
      existingAmenities: ['صالة رياضية للنساء', 'صالون رجالي', 'كهرباء مستقرة'],
      status: 'published',
      isVisible: true,
    );

    await tester.binding.setSurfaceSize(const Size(360, 800));
    await tester.pumpWidget(
      MaterialApp(
        home: RpProjectDetailsScreen(
          project: proj,
          service: service,
          initialUnits: const [],
        ),
      ),
    );
    await tester.pump();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -450));
    await tester.pump();

    expect(find.text('صالة رياضية للنساء'), findsOneWidget);
    expect(find.text('كهرباء مستقرة'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(null);
  });
}
