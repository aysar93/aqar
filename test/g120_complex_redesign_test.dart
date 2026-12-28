import 'package:aqar/residential_projects/models/rp_models.dart';
import 'package:aqar/residential_projects/screens/rp_complex_edit_screen.dart';
import 'package:aqar/residential_projects/screens/rp_project_details_screen.dart';
import 'package:aqar/residential_projects/services/rp_service.dart';
import 'package:aqar/residential_projects/widgets/rp_crystal_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const sampleComplex = RpProject(
    projectId: 'p_g120',
    name: 'سيدرا تاورز',
    nameEn: 'Sidra Towers & Villa',
    city: 'الرمادي',
    area: 'التأميم',
    nearestLandmark: 'قرب جامعة الأنبار',
    constructionStatus: 'under_construction',
    description:
        'مشروع سكني حديث متكامل الخدمات يمتد على مساحة واسعة مع أبراج سكنية وفلل خاصة ومناطق ترفيهية ومساحات خضراء واسعة وحدائق وخدمات متكاملة للأسر عبر وساطة عقارات الأنبار.',
    existingAmenities: [
      'صالة رياضية للنساء',
      'صالون نسائي',
      'استعلامات',
      'مركز صيانة',
      'ألعاب أطفال',
      'مركز صحي',
      'جامع',
      'جامع', // duplicate intentionally tested for deduplication
    ],
    status: 'published',
    isVisible: true,
    availableUnitsCount: 7,
  );

  const sampleUnits = [
    RpUnit(
      unitId: 'u1',
      projectId: 'p_g120',
      buildingId: 'b1',
      floorId: 'f1',
      unitNumber: 'A-101',
      unitType: 'apartment',
      grossArea: 105,
      bedrooms: 2,
      bathrooms: 2,
      price: 75000000,
      status: 'available',
    ),
    RpUnit(
      unitId: 'u2',
      projectId: 'p_g120',
      buildingId: 'b1',
      floorId: 'f2',
      unitNumber: 'V-201',
      unitType: 'villa',
      grossArea: 220,
      bedrooms: 4,
      bathrooms: 3,
      price: 185000000,
      status: 'available',
    ),
  ];

  testWidgets(
      'G120 Complex Details matches reference layout across 360/390/428/768 RTL Light & Dark with Crystal icons & unit filters',
      (tester) async {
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
          home: RpProjectDetailsScreen(
            key: ValueKey(size),
            project: sampleComplex,
            service: RpService(callOverride: (_, __) async => {}),
            initialUnits: sampleUnits,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('سيدرا تاورز'), findsWidgets);
      expect(find.text('تحت الإنشاء'), findsOneWidget);
      expect(find.text('عرض مخطط الأرض'), findsOneWidget);
      expect(find.text('حول المشروع'), findsOneWidget);
      expect(find.text('التواصل مع مركز المبيعات'), findsOneWidget);
      expect(find.byType(RpCrystalIcon), findsWidgets);

      Future<void> scrollTo(Finder f) async {
        await tester.ensureVisible(f.first);
        await tester.pumpAndSettle();
      }

      // Expand description
      await scrollTo(find.text('...اظهر المزيد', skipOffstage: false));
      await tester.tap(find.text('...اظهر المزيد'));
      await tester.pumpAndSettle();
      expect(find.text('إخفاء'), findsOneWidget);

      // Deduplicated amenities grid
      await scrollTo(find.text('وسائل الراحة', skipOffstage: false));
      expect(find.text('جامع'), findsOneWidget);
      expect(find.text('صالة رياضية للنساء'), findsOneWidget);

      // Unit type & room filtering
      await scrollTo(find.text('الوحدات السكنية (2)', skipOffstage: false));
      expect(find.text('الوحدات السكنية (2)'), findsOneWidget);
      final villaChip = find.descendant(
        of: find.byKey(const ValueKey('rp_unit_type_filters')),
        matching: find.text('فيلا'),
      );
      await tester.ensureVisible(villaChip);
      await tester.pumpAndSettle();
      await tester.tap(villaChip);
      await tester.pumpAndSettle();
      expect(find.text('الوحدات السكنية (1)'), findsOneWidget);
      expect(find.textContaining('V-201'), findsOneWidget);

      // Sales center bottom sheet (NO direct owner phone)
      await tester.tap(find.text('التواصل مع مركز المبيعات'));
      await tester.pumpAndSettle();
      expect(find.text('طلب موعد معاينة مجاني (بدون عربون)'), findsOneWidget);
      Navigator.of(tester.element(find.text('طلب موعد معاينة مجاني (بدون عربون)')))
          .pop();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
      'G120 Office-style Complex Edit Screen loads existing data, validates, adds custom amenity, and saves',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    Map<String, dynamic>? saved;
    final mockService = RpService(callOverride: (name, data) async {
      if (name == 'rpSaveProject') {
        saved = Map<String, dynamic>.from(data);
        return {'projectId': 'p_g120'};
      }
      return {};
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.light(),
        home: RpComplexEditScreen(
          service: mockService,
          project: sampleComplex,
          metrics: const RpDashboardMetrics(buildings: 2, floors: 10, units: 7),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('تعديل بيانات المجمع'), findsOneWidget);
    expect(find.text('سيدرا تاورز'), findsOneWidget);
    expect(find.text('Sidra Towers & Villa'), findsOneWidget);

    // Add custom amenity
    final customField = find.widgetWithText(
        TextField, 'إضافة خدمة مخصصة',
        skipOffstage: false);
    await tester.ensureVisible(customField);
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextField, 'إضافة خدمة مخصصة'),
        'شحن سيارات كهربائية');
    await tester.ensureVisible(find.text('إضافة', skipOffstage: false));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إضافة'));
    await tester.pumpAndSettle();
    expect(find.text('شحن سيارات كهربائية'), findsOneWidget);

    // Save changes via AppBar save icon
    await tester.tap(find.byTooltip('حفظ التعديلات'));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!['projectId'], 'p_g120');
    expect(saved!['name'], 'سيدرا تاورز');
    expect((saved!['existingAmenities'] as List),
        contains('شحن سيارات كهربائية'));
  });
}
