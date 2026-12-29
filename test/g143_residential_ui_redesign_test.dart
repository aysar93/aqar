import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:aqar/residential_projects/models/rp_models.dart';
import 'package:aqar/residential_projects/screens/rp_project_details_screen.dart';
import 'package:aqar/residential_projects/screens/rp_projects_list_screen.dart';
import 'package:aqar/residential_projects/screens/rp_unit_details_screen.dart';
import 'package:aqar/residential_projects/screens/rp_verification_screen.dart';
import 'package:aqar/residential_projects/services/rp_service.dart';
import 'package:aqar/residential_projects/widgets/rp_crystal_theme.dart';
import 'package:aqar/residential_projects/widgets/rp_design_system.dart';
import 'package:aqar/residential_projects/widgets/rp_home_complexes_section.dart';
import 'package:aqar/residential_projects/widgets/rp_mediation_dialogs.dart';
import 'package:aqar/residential_projects/widgets/rp_structure_management_view.dart';
import 'package:aqar/residential_projects/widgets/rp_verified_badge.dart';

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

  @override
  Future<List<RpBuilding>> fetchProjectBuildings(
    String projectId, {
    int limit = 100,
  }) async =>
      const [
        RpBuilding(
          buildingId: 'B1',
          projectId: 'p1',
          name: 'برج النخيل A',
          floorsCount: 5,
          status: 'active',
        ),
      ];

  @override
  Future<List<RpFloor>> fetchBuildingFloors(
    String projectId,
    String buildingId, {
    int limit = 100,
  }) async =>
      const [
        RpFloor(
          floorId: 'F0',
          projectId: 'p1',
          buildingId: 'B1',
          floorNumber: 0,
          label: 'الطابق الأرضي',
        ),
        RpFloor(
          floorId: 'F1',
          projectId: 'p1',
          buildingId: 'B1',
          floorNumber: 1,
          label: 'الطابق الأول',
        ),
      ];

  @override
  Future<List<RpUnit>> fetchProjectUnitsForManagement(
    String projectId, {
    String? buildingId,
    String? floorId,
    int limit = 100,
  }) async =>
      units.where((u) => u.projectId == projectId).toList();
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

  testWidgets(
      'G146 search hint, filter bottom sheet open/apply/reopen/clear without hang',
      (tester) async {
    final service = _FakeRpService(_sampleProjects(), _sampleUnits());
    await tester.binding.setSurfaceSize(const Size(390, 844));
    await tester.pumpWidget(
      MaterialApp(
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

    // No ellipsis in search hint
    expect(find.text('ابحث عن مجمع سكني'), findsOneWidget);
    expect(find.text('ابحث عن مجمع سكني...'), findsNothing);

    // Open filter sheet
    await tester.tap(find.byIcon(Icons.tune_outlined));
    await tester.pumpAndSettle();
    expect(find.text('تصفية المجمعات السكنية'), findsOneWidget);

    // Select city chip 'الرمادي' and apply
    await tester.tap(find.text('الرمادي').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('تطبيق الفلاتر'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تطبيق الفلاتر'));
    await tester.pumpAndSettle();
    expect(find.text('المجمعات السكنية (1)'), findsOneWidget);

    // Reopen filter sheet and clear
    await tester.tap(find.byIcon(Icons.tune_outlined));
    await tester.pumpAndSettle();
    expect(find.text('تصفية المجمعات السكنية'), findsOneWidget);
    await tester.ensureVisible(find.text('إعادة تعيين'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إعادة تعيين'));
    await tester.pumpAndSettle();
    expect(find.text('المجمعات السكنية (2)'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets(
      'G146 hero single photo PageView, distinct amenity icons, unit card opens RpUnitDetailsScreen',
      (tester) async {
    final projects = [
      const RpProject(
        projectId: 'p1',
        name: 'مجمع النخيل',
        city: 'الرمادي',
        area: 'شارع 60',
        status: 'published',
        isVisible: true,
        constructionStatus: 'under_construction',
        startingPrice: 240000000,
        availableUnitsCount: 1,
        mediaUrls: [
          'https://example.com/1.jpg',
          'https://example.com/2.jpg',
          'https://example.com/3.jpg',
        ],
        existingAmenities: ['security_24_7', 'mosque', 'parking', 'kids_area'],
        description: 'وصف مشروع.',
      ),
    ];
    final units = [
      const RpUnit(
        unitId: 'u1',
        projectId: 'p1',
        buildingId: 'B1',
        floorId: 'F1',
        unitNumber: 'A-101',
        unitType: 'apartment',
        description: 'شقة بإطلالة مميزة',
        grossArea: 145,
        netArea: 130,
        bedrooms: 3,
        bathrooms: 2,
        livingRooms: 1,
        price: 240000000,
        status: 'available',
      ),
    ];
    final service = _FakeRpService(projects, units);

    // Distinct icons check
    expect(RpAmenityCatalog.iconFor('security_24_7'),
        isNot(Icons.check_circle_outline));
    expect(RpAmenityCatalog.iconFor('mosque'),
        isNot(Icons.check_circle_outline));
    expect(RpAmenityCatalog.iconFor('parking'),
        isNot(Icons.check_circle_outline));
    expect(RpAmenityCatalog.iconFor('kids_area'),
        isNot(Icons.check_circle_outline));

    for (final width in [350.0, 390.0]) {
      await tester.binding.setSurfaceSize(Size(width, 844));
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: RpProjectDetailsScreen(
              project: projects.first,
              service: service,
              initialUnits: units,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byKey(const ValueKey('rp_hero_single_photo_pageview')),
          findsOneWidget);
      expect(find.text('1 / 3'), findsOneWidget);
      expect(find.text('عرض مخطط المجمع'), findsOneWidget);
      expect(find.text('أمن وحراسة 24/7'), findsOneWidget);
      expect(find.text('جامع'), findsOneWidget);
      expect(find.textContaining('طلب معاينة مجانية'), findsNothing);
      expect(tester.takeException(), isNull);
    }

    // Scroll to unit card and tap it to open RpUnitDetailsScreen
    await tester.ensureVisible(find.textContaining('رقم A-101').first);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.textContaining('رقم A-101').first);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(RpUnitDetailsScreen), findsOneWidget);
    expect(find.text('شقة بإطلالة مميزة'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets(
      'G147 single-row summary (Units|Prices|Areas), hero logo presence/absence, and horizontal filters',
      (tester) async {
    final service = _FakeRpService(_sampleProjects(), _sampleUnits());

    // 1. Single-row summary & hero logo across 360/390/428/768
    const projectWithLogo = RpProject(
      projectId: 'p_logo',
      name: 'مجمع الشعار',
      city: 'الرمادي',
      status: 'published',
      isVisible: true,
      constructionStatus: 'completed',
      startingPrice: 240000000,
      availableUnitsCount: 3,
      logoUrl: 'https://example.com/logo.png',
      mediaUrls: ['https://example.com/hero.jpg'],
    );
    const projectNoLogo = RpProject(
      projectId: 'p_nologo',
      name: 'مجمع بدون شعار',
      city: 'الرمادي',
      status: 'published',
      isVisible: true,
      constructionStatus: 'completed',
      startingPrice: 240000000,
      availableUnitsCount: 3,
      logoUrl: '',
      mediaUrls: ['https://example.com/hero.jpg'],
    );

    for (final width in [360.0, 390.0, 428.0, 768.0]) {
      await tester.binding.setSurfaceSize(Size(width, 844));
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: RpProjectDetailsScreen(
              project: projectWithLogo,
              service: service,
              initialUnits: _sampleUnits(),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      final unitsY = tester.getCenter(find.text('الوحدات')).dy;
      final pricesY = tester.getCenter(find.text('الأسعار')).dy;
      final areasY = tester.getCenter(find.text('المساحات')).dy;
      expect((unitsY - pricesY).abs(), lessThan(8.0));
      expect((pricesY - areasY).abs(), lessThan(8.0));
      expect(find.byKey(const ValueKey('rp_hero_complex_logo')), findsOneWidget);
      expect(tester.takeException(), isNull);
    }

    // Without logo: no empty box rendered
    await tester.binding.setSurfaceSize(const Size(390, 844));
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: RpProjectDetailsScreen(
            project: projectNoLogo,
            service: service,
            initialUnits: _sampleUnits(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const ValueKey('rp_hero_complex_logo')), findsNothing);

    // 2. Horizontal swipeable filters + search bar integration
    await tester.pumpWidget(
      MaterialApp(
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
    expect(find.byKey(const ValueKey('rp_list_horizontal_filters')),
        findsOneWidget);
    final filterScroll = find.descendant(
      of: find.byKey(const ValueKey('rp_list_horizontal_filters')),
      matching: find.byType(Scrollable),
    );
    final completedPill = find.descendant(
      of: find.byKey(const ValueKey('rp_list_horizontal_filters')),
      matching: find.text('مكتمل'),
    );
    await tester.scrollUntilVisible(completedPill, 150, scrollable: filterScroll);
    await tester.pumpAndSettle();
    await tester.tap(completedPill);
    await tester.pumpAndSettle();
    expect(find.text('المجمعات السكنية (1)'), findsOneWidget);
    final allPill = find.descendant(
      of: find.byKey(const ValueKey('rp_list_horizontal_filters')),
      matching: find.text('الكل'),
    );
    await tester.scrollUntilVisible(allPill, -150, scrollable: filterScroll);
    await tester.pumpAndSettle();
    await tester.tap(allPill);
    await tester.pumpAndSettle();
    expect(find.text('المجمعات السكنية (2)'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets(
      'G148 verified complex badge shown ONLY when verified, and verification UI renders adaptive docs & admin review',
      (tester) async {
    const verifiedProject = RpProject(
      projectId: 'p_ver',
      name: 'مجمع النخبة الموثق',
      city: 'الرمادي',
      status: 'published',
      isVisible: true,
      constructionStatus: 'completed',
      verificationStatus: 'verified',
      logoUrl: 'https://example.com/logo.png',
    );
    const unverifiedProject = RpProject(
      projectId: 'p_unver',
      name: 'مجمع قيد المراجعة',
      city: 'الرمادي',
      status: 'published',
      isVisible: true,
      constructionStatus: 'under_construction',
      verificationStatus: 'under_review',
    );
    final service = _FakeRpService(
      const [verifiedProject, unverifiedProject],
      _sampleUnits(),
    );

    await tester.binding.setSurfaceSize(const Size(390, 844));
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: RpProjectDetailsScreen(
            project: verifiedProject,
            service: service,
            initialUnits: _sampleUnits(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byType(RpVerifiedBadge), findsOneWidget);
    // G149/G150: icon-only badge (no text label on page); tapping opens dialog with approved G150 copy
    expect(find.text('مجمع موثّق'), findsNothing);
    await tester.tap(find.byType(RpVerifiedBadge));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('مجمع موثّق'), findsOneWidget);
    expect(find.text(RpVerifiedBadge.dialogBodyParagraph1), findsOneWidget);
    expect(find.text(RpVerifiedBadge.dialogBodyParagraph2), findsOneWidget);
    await tester.tap(find.text('حسناً'));
    await tester.pump(const Duration(milliseconds: 300));

    // Unverified project MUST NOT show RpVerifiedBadge
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: RpProjectDetailsScreen(
            project: unverifiedProject,
            service: service,
            initialUnits: _sampleUnits(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byType(RpVerifiedBadge), findsNothing);

    // Owner Verification screen renders adaptive documents for completed complex
    final mockVerService = RpService(callOverride: (name, data) async {
      if (name == 'rpManageVerification' && data['action'] == 'get') {
        return {
          'projectId': 'p_ver',
          'verification': {
            'status': 'needs_documents',
            'reviewNote': 'يرجى إرفاق إجازة البناء',
            'documents': [],
            'history': [],
          },
        };
      }
      return {};
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RpComplexVerificationView(
            projects: const [verifiedProject],
            service: mockVerService,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('توثيق المجمع السكني'), findsOneWidget);
    expect(find.textContaining('مستند إكمال البناء أو الإشغال'), findsOneWidget);
    expect(find.textContaining('يرجى إرفاق إجازة البناء'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets(
      'G150 complex card has zero BoxShadow around image and left-aligned price without overlap',
      (tester) async {
    final service = _FakeRpService(_sampleProjects(), _sampleUnits());
    await tester.binding.setSurfaceSize(const Size(390, 844));
    await tester.pumpWidget(
      MaterialApp(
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

    final cardContainer = tester.widget<Container>(
      find.byKey(const ValueKey('rp_complex_card_container')).first,
    );
    final dec = cardContainer.decoration as BoxDecoration;
    expect(dec.boxShadow, isNull);

    // Price is positioned cleanly on the left side of the RTL card without overlapping the name
    final cardRect = tester.getRect(
      find.byKey(const ValueKey('rp_complex_card_container')).first,
    );
    final nameRect = tester.getRect(find.text('مجمع الرمادي السكني').first);
    final priceRect =
        tester.getRect(find.byKey(const ValueKey('rp_complex_card_price')).first);
    expect(priceRect.right, lessThanOrEqualTo(nameRect.left));
    expect((priceRect.left - cardRect.left).abs(), lessThan(24));
    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets(
      'G152 RpStructureManagementView renders Buildings/Floors/Units cleanly across 360/390/428/768 RTL Light/Dark and supports 7 unit types',
      (tester) async {
    final service = _FakeRpService(_sampleProjects(), _sampleUnits());
    for (final brightness in [Brightness.light, Brightness.dark]) {
      for (final width in [360.0, 390.0, 428.0, 768.0]) {
        await tester.binding.setSurfaceSize(Size(width, 844));
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              brightness: brightness,
              // Simulate AppTheme's infinite-width button themes to verify G152 fix
              elevatedButtonTheme: ElevatedButtonThemeData(
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 52),
                ),
              ),
              outlinedButtonTheme: OutlinedButtonThemeData(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 52),
                ),
              ),
            ),
            home: Builder(
              builder: (ctx) => Theme(
                data: RpDesignSystem.theme(ctx),
                child: Directionality(
                  textDirection: TextDirection.rtl,
                  child: Scaffold(
                    body: RpStructureManagementView(
                      projects: _sampleProjects(),
                      service: service,
                      initialMode: 'buildings_floors',
                      onRefreshParent: () async {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('برج النخيل A'), findsOneWidget);
        expect(find.text('الطابق الأرضي'), findsOneWidget);
        expect(find.text('الطابق الأول'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    }

    // Units mode: open Add Unit dialog and verify 'أخرى / مخصص' + negative price rejection
    await tester.binding.setSurfaceSize(const Size(390, 844));
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: RpStructureManagementView(
              projects: _sampleProjects(),
              service: service,
              initialMode: 'units',
              onRefreshParent: () async {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('A-101'), findsOneWidget);

    await tester.tap(find.text('إضافة وحدة'));
    await tester.pumpAndSettle();
    expect(find.text('إضافة وحدة سكنية'), findsOneWidget);

    // Open unit type dropdown and verify 7th type 'أخرى / مخصص' exists
    await tester.tap(find.text('شقة').first);
    await tester.pumpAndSettle();
    expect(find.text('أخرى / مخصص').last, findsOneWidget);
    await tester.tap(find.text('أخرى / مخصص').last);
    await tester.pumpAndSettle();

    // Enter negative price and submit -> validator rejects
    await tester.enterText(
      find.widgetWithText(TextField, 'رقم الوحدة *'),
      'T-999',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'السعر (د.ع)'),
      '-500',
    );
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'يرجى إدخال قيم رقمية صحيحة غير سالبة للمساحة والسعر والغرف.',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets(
      'G153 Edit Unit dialog has zero cut-off Arabic labels and RpMediationLogView renders across 360/390/428/768 RTL Light/Dark',
      (tester) async {
    final service = _FakeRpService(_sampleProjects(), _sampleUnits());
    for (final brightness in [Brightness.light, Brightness.dark]) {
      for (final width in [360.0, 390.0, 428.0, 768.0]) {
        await tester.binding.setSurfaceSize(Size(width, 844));
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness),
            home: Builder(
              builder: (ctx) => Theme(
                data: RpDesignSystem.theme(ctx),
                child: Directionality(
                  textDirection: TextDirection.rtl,
                  child: Scaffold(
                    body: RpStructureManagementView(
                      projects: _sampleProjects(),
                      service: service,
                      initialMode: 'units',
                      onRefreshParent: () async {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byTooltip('تعديل الوحدة').first);
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('تعديل الوحدة').first);
        await tester.pumpAndSettle();
        expect(find.text('تعديل وحدة سكنية'), findsOneWidget);
        expect(find.text('الواجهة / الإطلالة'), findsOneWidget);
        expect(find.text('خطة الدفع'), findsOneWidget);
        expect(find.text('شرفة'), findsOneWidget);
        expect(find.text('موقف سيارة'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('إلغاء'));
        await tester.pumpAndSettle();
      }
    }

    // Verify RpMediationLogView renders cleanly with chronological messages
    final logService = RpService(
      fetchMessagesOverride: ({
        required String requestId,
        String? channel,
        bool onlyApprovedNonInternal = false,
        int limit = 30,
        int? beforeCreatedAtMs,
      }) async =>
          const [
        RpMediationMessage(
          messageId: 'm1',
          requestId: 'req_1',
          requestCode: 'RP-1001',
          projectId: 'p1',
          unitId: 'u1',
          channel: 'customer',
          senderRole: 'admin',
          senderName: 'إدارة عقارات الأنبار',
          eventType: 'status_update',
          text: 'تم استلام طلبكم وجارٍ تنسيق المعاينة عبر المنصة.',
          createdAtMs: 1735500000000,
        ),
      ],
    );
    await tester.binding.setSurfaceSize(const Size(360, 844));
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: RpMediationLogView(
              projects: _sampleProjects(),
              requests: const [],
              service: logService,
              cardBg: Colors.white,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('سجل المراسلات والتواصل الرسمي'), findsOneWidget);
    expect(
      find.text('تم استلام طلبكم وجارٍ تنسيق المعاينة عبر المنصة.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets(
      'G154 Unit photo cards expose >=48x48 Delete and Replace targets with tooltips and zero overflow',
      (tester) async {
    final unitWithPhotos = [
      const RpUnit(
        unitId: 'u_img',
        projectId: 'p1',
        buildingId: 'B1',
        floorId: 'F1',
        unitNumber: 'B-202',
        unitType: 'apartment',
        grossArea: 145,
        price: 240000000,
        status: 'available',
        images: [
          'https://example.com/1.jpg',
          'https://example.com/2.jpg',
          'https://example.com/3.jpg',
        ],
      ),
    ];
    final service = _FakeRpService(_sampleProjects(), unitWithPhotos);
    await tester.binding.setSurfaceSize(const Size(360, 844));
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) => Theme(
            data: RpDesignSystem.theme(ctx),
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: Scaffold(
                body: RpStructureManagementView(
                  projects: _sampleProjects(),
                  service: service,
                  initialMode: 'units',
                  onRefreshParent: () async {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('تعديل الوحدة').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('تعديل الوحدة').first);
    await tester.pumpAndSettle();

    expect(find.text('صور الوحدة (3)'), findsOneWidget);
    final delFinder = find.byKey(const ValueKey('rp_unit_img_delete_0'));
    final repFinder = find.byKey(const ValueKey('rp_unit_img_replace_0'));
    await tester.ensureVisible(delFinder);
    await tester.pumpAndSettle();
    expect(tester.getSize(delFinder).width, greaterThanOrEqualTo(48.0));
    expect(tester.getSize(delFinder).height, greaterThanOrEqualTo(48.0));
    expect(tester.getSize(repFinder).width, greaterThanOrEqualTo(48.0));
    expect(tester.getSize(repFinder).height, greaterThanOrEqualTo(48.0));

    // Delete photo #1 (index 0) and confirm count drops 3 -> 2
    await tester.tap(delFinder);
    await tester.pumpAndSettle();
    expect(find.text('صور الوحدة (2)'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.binding.setSurfaceSize(null);
  });
}
