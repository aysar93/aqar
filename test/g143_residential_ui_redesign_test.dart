import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:aqar/residential_projects/models/rp_models.dart';
import 'package:aqar/residential_projects/screens/rp_project_details_screen.dart';
import 'package:aqar/residential_projects/screens/rp_projects_list_screen.dart';
import 'package:aqar/residential_projects/services/rp_service.dart';
import 'package:aqar/residential_projects/widgets/rp_home_complexes_section.dart';

class _FakeRpService extends RpService {
  _FakeRpService(this.projects, this.units);

  final List<RpProject> projects;
  final List<RpUnit> units;

  @override
  Future<List<RpProject>> fetchPublishedProjects({
    int limit = 20,
    DocumentSnapshot? startAfter,
  }) async =>
      projects;

  @override
  Future<List<RpBanner>> fetchActiveBanners() async => const [];

  @override
  Future<List<RpUnit>> fetchProjectUnits(
    String projectId, {
    int limit = 50,
  }) async =>
      units.where((u) => u.projectId == projectId).toList();

  @override
  Future<Set<String>> fetchFavoriteProjectIds() async => {'p1'};

  @override
  Future<bool> toggleFavorite(String projectId) async => true;
}

List<RpProject> _sampleProjects() => [
      const RpProject(
        projectId: 'p1',
        name: 'مجمع الرمادي السكني',
        city: 'الرمادي',
        area: 'شارع 60',
        status: 'published',
        isVisible: true,
        constructionStatus: 'completed',
        startingPrice: 240000000,
        availableUnitsCount: 6,
        towersCount: 2,
        totalLandArea: 12000,
        developerName: 'شركة المطور المخفية',
        existingAmenities: ['أمن وحراسة', 'حديقة', 'مصاعد'],
        description: 'مشروع سكني متكامل في الرمادي.',
      ),
      const RpProject(
        projectId: 'p2',
        name: 'مجمع الفلوجة الحديث',
        city: 'الفلوجة',
        area: 'الحي السكني',
        status: 'published',
        isVisible: true,
        constructionStatus: 'under_construction',
        startingPrice: 195000000,
        availableUnitsCount: 4,
        towersCount: 1,
        totalLandArea: 8500,
      ),
    ];

List<RpUnit> _sampleUnits() => [
      const RpUnit(
        unitId: 'u1',
        projectId: 'p1',
        buildingId: 'B1',
        floorId: 'F1',
        unitNumber: 'A-101',
        unitType: 'apartment',
        grossArea: 145,
        bedrooms: 3,
        bathrooms: 2,
        price: 240000000,
        status: 'available',
      ),
    ];

void main() {
  testWidgets(
      'G143 RpProjectsListScreen renders cleanly across 360/390/428/768 RTL Light/Dark without arrows or overflow',
      (tester) async {
    final service = _FakeRpService(_sampleProjects(), _sampleUnits());

    for (final width in [360.0, 390.0, 428.0, 768.0]) {
      for (final brightness in [Brightness.light, Brightness.dark]) {
        await tester.binding.setSurfaceSize(Size(width, 820));
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness),
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: RpProjectsListScreen(
                service: service,
                initialProjects: _sampleProjects(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('المجمعات السكنية (2)'), findsOneWidget);
        expect(find.text('مجمع الرمادي السكني'), findsOneWidget);
        // G144: header card & truncated AppBar title must be removed
        expect(find.text('المشاريع العقارية'), findsNothing);
        expect(find.text('المشاريع السكنية'), findsNothing);
        expect(find.byIcon(Icons.chevron_left_rounded), findsNothing);
        expect(find.byIcon(Icons.chevron_right_rounded), findsNothing);
        expect(find.byIcon(Icons.arrow_forward_ios_rounded), findsNothing);
      }
    }
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets(
      'G143 RpProjectDetailsScreen removes creator section & arrows across 360/390/428/768 RTL Light/Dark',
      (tester) async {
    final projects = _sampleProjects();
    final units = _sampleUnits();
    final service = _FakeRpService(projects, units);

    for (final width in [360.0, 390.0, 428.0, 768.0]) {
      for (final brightness in [Brightness.light, Brightness.dark]) {
        await tester.binding.setSurfaceSize(Size(width, 840));
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness),
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: RpProjectDetailsScreen(
                project: projects.first,
                service: service,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('مجمع الرمادي السكني'), findsWidgets);
        expect(find.textContaining('تم الإنشاء بواسطة'), findsNothing);
        expect(find.text('شركة المطور المخفية'), findsNothing);
        expect(find.byIcon(Icons.arrow_forward_ios_rounded), findsNothing);
        expect(find.byIcon(Icons.chevron_left_rounded), findsNothing);
        expect(find.byIcon(Icons.chevron_right_rounded), findsNothing);
        expect(find.text('التواصل مع مركز المبيعات'), findsOneWidget);
      }
    }
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('G143 HomeResidentialComplexesSection hides when empty and renders when populated',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HomeResidentialComplexesSection(
            overrideProjectsStream: Stream.value(const []),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('المجمعات السكنية'), findsNothing);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: HomeResidentialComplexesSection(
              overrideProjectsStream: Stream.value(_sampleProjects()),
              serviceOverride: _FakeRpService(_sampleProjects(), _sampleUnits()),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('المجمعات السكنية'), findsOneWidget);
    expect(find.text('مجمع الرمادي السكني'), findsOneWidget);
  });

  testWidgets('G144 horizontal amenities strip & interactive unit type/bedroom filters work cleanly',
      (tester) async {
    final projects = _sampleProjects();
    final units = [
      ..._sampleUnits(),
      const RpUnit(
        unitId: 'u2',
        projectId: 'p1',
        buildingId: 'B1',
        floorId: 'F2',
        unitNumber: 'V-202',
        unitType: 'villa',
        grossArea: 300,
        bedrooms: 5,
        bathrooms: 4,
        price: 450000000,
        status: 'available',
      ),
    ];
    final service = _FakeRpService(projects, units);

    await tester.binding.setSurfaceSize(const Size(390, 844));
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: RpProjectDetailsScreen(
            project: projects.first,
            service: service,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('rp_amenities_horizontal_strip')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('rp_unit_type_filters')), findsOneWidget);
    expect(find.byKey(const ValueKey('rp_unit_bedroom_filters')), findsOneWidget);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -650));
    await tester.pumpAndSettle();
    expect(find.text('الوحدات السكنية (2)'), findsOneWidget);

    // Tap 'فيلا' filter pill and verify count drops to 1
    await tester.tap(find.descendant(
      of: find.byKey(const ValueKey('rp_unit_type_filters')),
      matching: find.text('فيلا'),
    ));
    await tester.pumpAndSettle();
    expect(find.text('الوحدات السكنية (1)'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(null);
  });
}
