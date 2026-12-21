import 'package:aqar/campaigns/admin/admin_campaign_editor_screen.dart';
import 'package:aqar/campaigns/admin/admin_campaigns_dashboard_screen.dart';
import 'package:aqar/core/widgets/admin_section_nav_bar.dart';
import 'package:aqar/campaigns/models/campaign_model.dart';
import 'package:aqar/campaigns/services/campaign_service.dart';
import 'package:aqar/campaigns/widgets/interactive_story_campaign_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

CampaignModel _sampleCampaign({
  String id = 'camp_1',
  String internalName = 'حملة انضمام المندوبين',
  CampaignType type = CampaignType.joinRepresentative,
  CampaignStatus status = CampaignStatus.published,
  CampaignPlacement placement = CampaignPlacement.afterFeaturedProperties,
  CampaignAudience audience = CampaignAudience.all,
  CampaignActionType actionType = CampaignActionType.joinRepresentative,
  String actionTarget = '',
  DateTime? startAt,
  DateTime? endAt,
  int priority = 1,
  int cooldownHours = 0,
  int maxImpressionsPerUser = 0,
  List<CampaignSlide>? slides,
  CampaignPlaybackConfig playback = const CampaignPlaybackConfig(),
}) {
  return CampaignModel(
    id: id,
    internalName: internalName,
    type: type,
    eyebrow: 'فرصة دخل مرنة',
    title: 'انضم إلينا كمندوب عقاري',
    subtitle: 'سجّل المكاتب والشاليهات واحصل على عمولات موثقة',
    ctaText: 'انضم إلينا كمندوب',
    themePreset: CampaignThemePreset.navyGold,
    status: status,
    placement: placement,
    audience: audience,
    priority: priority,
    actionType: actionType,
    actionTarget: actionTarget,
    startAt: startAt,
    endAt: endAt,
    cooldownHours: cooldownHours,
    maxImpressionsPerUser: maxImpressionsPerUser,
    playback: playback,
    impressionsCount: 120,
    clicksCount: 24,
    submissionsCount: 6,
    slides: slides ??
        const [
          CampaignSlide(
            id: 's1',
            mediaType: CampaignMediaType.image,
            mediaUrl: 'https://example.com/1.jpg',
            title: 'انضم إلينا كمندوب عقاري',
            durationSeconds: 5,
          ),
          CampaignSlide(
            id: 's2',
            mediaType: CampaignMediaType.image,
            mediaUrl: 'https://example.com/2.jpg',
            title: 'عمولات موثّقة وشفافة',
            durationSeconds: 5,
          ),
          CampaignSlide(
            id: 's3',
            mediaType: CampaignMediaType.image,
            mediaUrl: 'https://example.com/3.jpg',
            title: 'شارك رابط الإحالة بسهولة',
            durationSeconds: 5,
          ),
        ],
  );
}

class _RecordingCampaignService implements CampaignService {
  CampaignModel? savedCampaign;

  @override
  Future<void> updateCampaign(CampaignModel campaign) async {
    savedCampaign = campaign;
  }

  @override
  Future<String> createCampaign(CampaignModel campaign) async {
    savedCampaign = campaign;
    return campaign.id.isEmpty ? 'camp_saved_new' : campaign.id;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    CampaignService.resetForTesting();
  });

  tearDown(() {
    CampaignService.resetForTesting();
  });

  group('CampaignModel — Serialization, Scheduling & Validation', () {
    test('round-trips toMap/fromMap preserving slides, playback, and metrics',
        () {
      final original = _sampleCampaign(
        id: 'camp_roundtrip',
        type: CampaignType.venueBookingInvite,
        placement: CampaignPlacement.afterMostViewed,
        audience: CampaignAudience.signedInOnly,
        actionType: CampaignActionType.addVenue,
      );
      final restored = CampaignModel.fromMap(original.id, original.toMap());

      expect(restored.id, original.id);
      expect(restored.internalName, original.internalName);
      expect(restored.type, CampaignType.venueBookingInvite);
      expect(restored.placement, CampaignPlacement.afterMostViewed);
      expect(restored.audience, CampaignAudience.signedInOnly);
      expect(restored.actionType, CampaignActionType.addVenue);
      expect(restored.slides.length, 3);
      expect(restored.ctrPercent, closeTo(20.0, 0.01));
    });

    test('computes effectiveStatus accurately across schedule boundaries', () {
      final now = DateTime(2026, 12, 15, 12, 0);
      final future = _sampleCampaign(
        status: CampaignStatus.published,
        startAt: now.add(const Duration(hours: 2)),
      );
      final ended = _sampleCampaign(
        status: CampaignStatus.published,
        endAt: now.subtract(const Duration(minutes: 1)),
      );
      final paused = _sampleCampaign(status: CampaignStatus.paused);
      final active = _sampleCampaign(
        status: CampaignStatus.published,
        startAt: now.subtract(const Duration(hours: 1)),
        endAt: now.add(const Duration(hours: 1)),
      );

      expect(future.effectiveStatus(now), CampaignStatus.scheduled);
      expect(ended.effectiveStatus(now), CampaignStatus.ended);
      expect(paused.effectiveStatus(now), CampaignStatus.paused);
      expect(active.effectiveStatus(now), CampaignStatus.published);
    });

    test('validateForPublish rejects missing fields, bad URLs, and inverted dates',
        () {
      final invalidUrl = _sampleCampaign(
        actionType: CampaignActionType.externalUrl,
        actionTarget: 'ftp://bad',
      );
      expect(invalidUrl.validateForPublish(), isNotEmpty);

      final badDates = _sampleCampaign(
        startAt: DateTime(2026, 12, 20),
        endAt: DateTime(2026, 12, 19),
      );
      expect(badDates.validateForPublish(), isNotEmpty);

      final valid = _sampleCampaign();
      expect(valid.validateForPublish(), isEmpty);
    });
  });

  group('CampaignEligibilityEngine — Audience, Placement & Frequency Caps', () {
    test('enforces audience targeting, cooldown, max impressions, and priority',
        () {
      final now = DateTime(2026, 12, 15, 12, 0);
      final guestOnly = _sampleCampaign(
        id: 'c_guest',
        audience: CampaignAudience.guestsOnly,
        priority: 2,
      );
      final signedInOnly = _sampleCampaign(
        id: 'c_signed',
        audience: CampaignAudience.signedInOnly,
        priority: 1,
      );
      final capped = _sampleCampaign(
        id: 'c_capped',
        maxImpressionsPerUser: 2,
      );
      final cooled = _sampleCampaign(
        id: 'c_cool',
        cooldownHours: 24,
      );

      const guest = CampaignViewerContext();
      const signedIn = CampaignViewerContext(uid: 'u123');

      expect(
        CampaignEligibilityEngine.isEligibleForViewer(guestOnly, guest, now: now),
        isTrue,
      );
      expect(
        CampaignEligibilityEngine.isEligibleForViewer(guestOnly, signedIn,
            now: now),
        isFalse,
      );
      expect(
        CampaignEligibilityEngine.isEligibleForViewer(signedInOnly, signedIn,
            now: now),
        isTrue,
      );
      expect(
        CampaignEligibilityEngine.isEligibleForViewer(
          capped,
          signedIn,
          now: now,
          localImpressionCount: 2,
        ),
        isFalse,
      );
      expect(
        CampaignEligibilityEngine.isEligibleForViewer(
          cooled,
          signedIn,
          now: now,
          lastSeenAt: now.subtract(const Duration(hours: 6)),
        ),
        isFalse,
      );
      expect(
        CampaignEligibilityEngine.isEligibleForViewer(
          cooled,
          signedIn,
          now: now,
          lastSeenAt: now.subtract(const Duration(hours: 25)),
        ),
        isTrue,
      );
    });

    test('recordImpression deduplicates repeated calls in the same session',
        () async {
      final events = <String>[];
      CampaignService.publishedStreamOverride = const Stream.empty();
      CampaignService.analyticsObserver = (id, ev) => events.add('$id:$ev');

      final svc = CampaignService();
      await svc.recordImpression('camp_dedupe');
      await svc.recordImpression('camp_dedupe');
      await svc.recordClick('camp_dedupe');

      expect(events, ['camp_dedupe:impression', 'camp_dedupe:click']);
    });
  });

  group('InteractiveStoryCampaignCard & HomeCampaignPlacementSlot Widgets', () {
    testWidgets(
        'renders multi-slide story card, switches slides manually, pauses, and triggers CTA without overflow on 320px',
        (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var ctaTapped = false;
      final campaign = _sampleCampaign(
        playback: const CampaignPlaybackConfig(
          autoAdvance: false,
          allowDismiss: true,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          themeMode: ThemeMode.dark,
          darkTheme: ThemeData.dark(useMaterial3: true),
          home: Scaffold(
            body: SingleChildScrollView(
              child: InteractiveStoryCampaignCard(
                campaign: campaign,
                isPreview: true,
                onCtaPressed: () => ctaTapped = true,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.text('انضم إلينا كمندوب عقاري'), findsOneWidget);
      expect(find.text('انضم إلينا كمندوب'), findsOneWidget);

      // Next slide button advances to slide 2
      await tester.tap(find.byKey(const Key('campaign_next_slide_btn')));
      await tester.pumpAndSettle();
      expect(find.text('عمولات موثّقة وشفافة'), findsOneWidget);

      // Pause button toggles cleanly
      await tester.tap(find.byKey(const Key('campaign_pause_btn')));
      await tester.pump();

      // CTA button fires callback
      await tester.tap(find.byKey(Key('campaign_cta_${campaign.id}')));
      await tester.pump();
      expect(ctaTapped, isTrue);

      // Dismiss hides the card
      await tester.tap(find.byKey(const Key('campaign_dismiss_btn')));
      await tester.pump();
      expect(find.text('عمولات موثّقة وشفافة'), findsNothing);
    });

    testWidgets('HomeCampaignPlacementSlot only renders matching placement',
        (tester) async {
      final c1 = _sampleCampaign(
        id: 'c_slot_match',
        placement: CampaignPlacement.afterFeaturedProperties,
        playback: const CampaignPlaybackConfig(autoAdvance: false),
      );
      CampaignService.publishedStreamOverride =
          Stream<List<CampaignModel>>.value([c1]).asBroadcastStream();

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  HomeCampaignPlacementSlot(
                    placement: CampaignPlacement.afterBanners,
                    viewer: CampaignViewerContext(),
                  ),
                  HomeCampaignPlacementSlot(
                    placement: CampaignPlacement.afterFeaturedProperties,
                    viewer: CampaignViewerContext(),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(InteractiveStoryCampaignCard), findsOneWidget);
      expect(find.text('انضم إلينا كمندوب عقاري'), findsOneWidget);
    });

    testWidgets(
        'AdminCampaignsDashboardScreen filters campaigns and opens live preview',
        (tester) async {
      final published = _sampleCampaign(
        id: 'c_pub',
        internalName: 'حملة المندوبين المنشورة',
        status: CampaignStatus.published,
        playback: const CampaignPlaybackConfig(autoAdvance: false),
      );
      final draft = _sampleCampaign(
        id: 'c_draft',
        internalName: 'حملة المسوّق العقاري المستقبلية',
        type: CampaignType.joinMarketerFuture,
        status: CampaignStatus.draft,
        playback: const CampaignPlaybackConfig(autoAdvance: false),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: AdminCampaignsDashboardScreen(
            campaignsStreamOverride: Stream.value([published, draft]),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('إدارة القصص والحملات'), findsOneWidget);
      expect(find.text('حملة المندوبين المنشورة'), findsOneWidget);
      expect(find.text('حملة المسوّق العقاري المستقبلية'), findsOneWidget);

      // Open live preview of first campaign
      await tester.tap(find.text('معاينة').first);
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveStoryCampaignCard), findsOneWidget);
    });

    test('all 9 CampaignType values round-trip cleanly and empty ctaText falls back', () {
      expect(CampaignType.values.length, 9);
      for (final type in CampaignType.values) {
        expect(CampaignType.fromKey(type.key), type);
      }
      final parsed = CampaignModel.fromMap('c_empty_cta', {
        'title': 'اختبار',
        'ctaText': '   ',
      });
      expect(parsed.ctaText, 'اكتشف الآن');
    });

    test('recordClick debounces rapid duplicate taps within 2 seconds', () async {
      final events = <String>[];
      CampaignService.publishedStreamOverride = const Stream.empty();
      CampaignService.analyticsObserver = (id, ev) => events.add('$id:$ev');

      final svc = CampaignService();
      await svc.recordClick('c_click_1');
      await svc.recordClick('c_click_1');
      expect(events, ['c_click_1:click']);
    });

    testWidgets(
        'HomeCampaignPlacementSlot prefetched mode enforces frequency caps and afterCategories placement',
        (tester) async {
      final c1 = _sampleCampaign(
        id: 'c_cap_1',
        placement: CampaignPlacement.afterCategories,
        maxImpressionsPerUser: 2,
        playback: const CampaignPlaybackConfig(autoAdvance: false),
      );

      // Under cap (1 < 2) => visible
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: HomeCampaignPlacementSlot(
                placement: CampaignPlacement.afterCategories,
                viewer: const CampaignViewerContext(uid: 'u1'),
                prefetchedCampaigns: [c1],
                impressionCounts: const {'c_cap_1': 1},
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(InteractiveStoryCampaignCard), findsOneWidget);

      // At cap (2 >= 2) => hidden
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: HomeCampaignPlacementSlot(
                placement: CampaignPlacement.afterCategories,
                viewer: const CampaignViewerContext(uid: 'u1'),
                prefetchedCampaigns: [c1],
                impressionCounts: const {'c_cap_1': 2},
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(InteractiveStoryCampaignCard), findsNothing);
    });

    testWidgets('joinMarketerFuture with futureComingSoon opens RTL coming-soon dialog',
        (tester) async {
      final marketer = _sampleCampaign(
        id: 'c_marketer',
        type: CampaignType.joinMarketerFuture,
        actionType: CampaignActionType.futureComingSoon,
        playback: const CampaignPlaybackConfig(autoAdvance: false),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: InteractiveStoryCampaignCard(
                campaign: marketer,
                isPreview: true,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final ctaFinder = find.text(marketer.ctaText);
      await tester.ensureVisible(ctaFinder);
      await tester.tap(ctaFinder);
      await tester.pumpAndSettle();
      expect(find.text('قريباً في عقارات الانبار'), findsOneWidget);
    });

    testWidgets('G16 — AdminSectionNavBar renders 320px RTL Light & Dark without overflow',
        (tester) async {
      for (final brightness in [Brightness.light, Brightness.dark]) {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        String selected = 'a';
        await tester.pumpWidget(
          MaterialApp(
            theme: brightness == Brightness.dark
                ? ThemeData.dark()
                : ThemeData.light(),
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: Scaffold(
                body: AdminSectionNavBar(
                  selectedId: selected,
                  onSelected: (id) => selected = id,
                  items: const [
                    AdminSectionNavItem(
                      id: 'a',
                      icon: Icons.insights_outlined,
                      title: 'المؤشرات',
                      badgeCount: 5,
                    ),
                    AdminSectionNavItem(
                      id: 'b',
                      icon: Icons.person_add_outlined,
                      title: 'طلبات الانضمام',
                      badgeCount: 2,
                      alertBadge: true,
                    ),
                    AdminSectionNavItem(
                      id: 'c',
                      icon: Icons.campaign_outlined,
                      title: 'المنشورة',
                    ),
                    AdminSectionNavItem(
                      id: 'd',
                      icon: Icons.schedule_outlined,
                      title: 'المجدولة',
                    ),
                    AdminSectionNavItem(
                      id: 'e',
                      icon: Icons.archive_outlined,
                      title: 'الأرشيف',
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('طلبات الانضمام'), findsOneWidget);
        await tester.tap(find.text('طلبات الانضمام'));
        expect(selected, 'b');
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('G16 — AdminCampaignsDashboardScreen uses horizontal nav bar and opens Analytics section',
        (tester) async {
      final pub = _sampleCampaign(
        id: 'c_nav_1',
        internalName: 'حملة اختبار الشريط',
        status: CampaignStatus.published,
        playback: const CampaignPlaybackConfig(autoAdvance: false),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: AdminCampaignsDashboardScreen(
            campaignsStreamOverride: Stream.value([pub]),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('campaigns_section_nav_bar')), findsOneWidget);
      expect(find.byKey(const Key('campaigns_section_icon_grid')), findsNothing);
      expect(find.byType(ChoiceChip), findsNothing);

      final analyticsNav = find.byKey(const Key('campaigns_nav_analytics'));
      await tester.ensureVisible(analyticsNav);
      await tester.tap(analyticsNav);
      await tester.pump();
      expect(find.text('ملخص الأداء الفعلي للحملات'), findsOneWidget);
    });

    testWidgets('G16 — AdminCampaignEditorScreen renders all 8 sections on 320px/360px Light & Dark with zero overflow',
        (tester) async {
      for (final width in [320.0, 360.0]) {
        for (final brightness in [Brightness.light, Brightness.dark]) {
          tester.view.physicalSize = Size(width, 700);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);

          await tester.pumpWidget(
            MaterialApp(
              theme: brightness == Brightness.dark
                  ? ThemeData.dark()
                  : ThemeData.light(),
              home: AdminCampaignEditorScreen(
                key: ValueKey('editor_${width.toInt()}_${brightness.name}'),
                existing: _sampleCampaign(id: 'c_edit_${width.toInt()}'),
              ),
            ),
          );
          await tester.pump();
          expect(find.text('1. المعلومات الأساسية'), findsOneWidget);

          await tester.drag(
              find.byKey(const Key('admin_campaign_editor_list')),
              const Offset(0, -1400));
          await tester.pump();
          expect(tester.takeException(), isNull);
        }
      }
    });

    testWidgets('G28 — AdminSectionNavBar switches active state, badges & RTL scroll on 320px without overflow',
        (tester) async {
      for (final brightness in [Brightness.light, Brightness.dark]) {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        String selected = 'a';
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey('g28_nav_app_${brightness.name}'),
            theme: brightness == Brightness.dark
                ? ThemeData.dark()
                : ThemeData.light(),
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: Scaffold(
                body: StatefulBuilder(
                  builder: (context, setState) {
                    return AdminSectionNavBar(
                      selectedId: selected,
                      onSelected: (id) => setState(() => selected = id),
                      items: const [
                        AdminSectionNavItem(
                          id: 'a',
                          icon: Icons.insights_outlined,
                          activeIcon: Icons.insights,
                          title: 'المؤشرات',
                          badgeCount: 5,
                          itemKey: Key('nav_item_a'),
                        ),
                        AdminSectionNavItem(
                          id: 'b',
                          icon: Icons.person_add_outlined,
                          activeIcon: Icons.person_add,
                          title: 'طلبات الانضمام',
                          badgeCount: 2,
                          alertBadge: true,
                          itemKey: Key('nav_item_b'),
                        ),
                        AdminSectionNavItem(
                          id: 'c',
                          icon: Icons.campaign_outlined,
                          activeIcon: Icons.campaign,
                          title: 'الحملات النشطة',
                          badgeCount: 120,
                          itemKey: Key('nav_item_c'),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('المؤشرات'), findsOneWidget);
        expect(find.text('طلبات الانضمام'), findsOneWidget);
        expect(find.text('99+'), findsOneWidget);
        expect(find.byIcon(Icons.insights), findsOneWidget);
        expect(find.byIcon(Icons.person_add_outlined), findsOneWidget);

        await tester.ensureVisible(find.byKey(const Key('nav_item_b')));
        await tester.tap(find.byKey(const Key('nav_item_b')));
        await tester.pumpAndSettle();
        expect(selected, 'b');
        expect(find.byIcon(Icons.person_add), findsOneWidget);
        expect(find.byIcon(Icons.insights_outlined), findsOneWidget);

        await tester.ensureVisible(find.byKey(const Key('nav_item_c')));
        await tester.tap(find.byKey(const Key('nav_item_c')));
        await tester.pumpAndSettle();
        expect(selected, 'c');
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets(
        'G22-C — InteractiveStoryCampaignCard long 2-line title and subtitle never overlap media stage or CTA',
        (tester) async {
      final longCampaign = CampaignModel(
        id: 'camp_long_wrap',
        internalName: 'حملة عنوان طويل جداً',
        type: CampaignType.joinRepresentative,
        eyebrow: 'فرصة مميزة في الأنبار',
        title: 'انضم الآن كمسوّق ومندوب عقاري معتمد في جميع مدن الأنبار',
        subtitle:
            'اختبار تشغيل الشرائح والتنقل داخل البطاقة التفاعلية مع وصف طويل يمتد إلى سطرين كاملين دون أي تداخل',
        ctaText: 'التقديم الآن',
        status: CampaignStatus.published,
        slides: const [
          CampaignSlide(
            id: 's1',
            mediaType: CampaignMediaType.image,
            mediaUrl: 'https://example.com/1.jpg',
            durationSeconds: 5,
          ),
          CampaignSlide(
            id: 's2',
            mediaType: CampaignMediaType.image,
            mediaUrl: 'https://example.com/2.jpg',
            durationSeconds: 5,
          ),
        ],
      );

      for (final width in [320.0, 390.0]) {
        tester.view.physicalSize = Size(width, 760);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.light(),
            home: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(1.25)),
              child: Directionality(
                textDirection: TextDirection.rtl,
                child: Scaffold(
                  body: SingleChildScrollView(
                    child: InteractiveStoryCampaignCard(
                      campaign: longCampaign,
                      isPreview: true,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);

        final subtitleRect = tester.getRect(find.text(longCampaign.subtitle));
        final switcherRect =
            tester.getRect(find.byType(AnimatedSwitcher).first);
        final ctaRect =
            tester.getRect(find.byKey(const Key('campaign_cta_camp_long_wrap')));

        expect(subtitleRect.bottom <= switcherRect.top + 1.0, isTrue,
            reason:
                'Subtitle bottom (${subtitleRect.bottom}) must stay above media stage top (${switcherRect.top})');
        expect(subtitleRect.bottom < ctaRect.top, isTrue);
      }
    });

    testWidgets(
        'G23-E — Campaign Editor manages thumbnailUrl & extraImageUrls (validation, add, reorder, delete, roundtrip)',
        (tester) async {
      expect(
        AdminCampaignEditorScreen.isValidHttpsImageUrl(
            'https://cdn.example.com/thumb.jpg'),
        isTrue,
      );
      expect(
        AdminCampaignEditorScreen.isValidHttpsImageUrl(
            'http://insecure.example.com/thumb.jpg'),
        isFalse,
      );
      expect(AdminCampaignEditorScreen.isValidHttpsImageUrl('   '), isFalse);

      final existingCampaign = CampaignModel(
        id: 'camp_g23_e',
        internalName: 'حملة معاينة الصور',
        type: CampaignType.commercialAd,
        title: 'عنوان الحملة',
        slides: const [
          CampaignSlide(
            id: 's_main',
            mediaType: CampaignMediaType.video,
            mediaUrl: 'https://example.com/video.mp4',
            durationSeconds: 10,
          ),
        ],
      );

      final service = _RecordingCampaignService();
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light(),
          home: AdminCampaignEditorScreen(
            existing: existingCampaign,
            service: service,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open slide metadata dialog
      await tester.ensureVisible(find.text('النص والمدة'));
      await tester.tap(find.text('النص والمدة'));
      await tester.pumpAndSettle();

      // Reject invalid HTTP thumbnail URL
      await tester.enterText(
        find.byKey(const Key('slide_meta_thumbnail_field')),
        'http://bad.example.com/t.jpg',
      );
      await tester.tap(find.byKey(const Key('slide_meta_save_btn')));
      await tester.pumpAndSettle();
      expect(find.textContaining('https://'), findsWidgets);

      // Set valid HTTPS thumbnail & add 2 extraImageUrls, reorder, delete 1
      await tester.ensureVisible(find.byKey(const Key('slide_meta_thumbnail_field')));
      await tester.enterText(
        find.byKey(const Key('slide_meta_thumbnail_field')),
        'https://cdn.example.com/thumb_ok.jpg',
      );
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('slide_meta_extra_url_field')));
      await tester.enterText(
        find.byKey(const Key('slide_meta_extra_url_field')),
        'https://cdn.example.com/extra_1.jpg',
      );
      await tester.ensureVisible(find.byKey(const Key('slide_meta_add_extra_btn')));
      await tester.tap(find.byKey(const Key('slide_meta_add_extra_btn')));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('slide_meta_extra_url_field')));
      await tester.enterText(
        find.byKey(const Key('slide_meta_extra_url_field')),
        'https://cdn.example.com/extra_2.jpg',
      );
      await tester.ensureVisible(find.byKey(const Key('slide_meta_add_extra_btn')));
      await tester.tap(find.byKey(const Key('slide_meta_add_extra_btn')));
      await tester.pumpAndSettle();

      // Also add extra_3 then delete it to verify deletion
      await tester.ensureVisible(find.byKey(const Key('slide_meta_extra_url_field')));
      await tester.enterText(
        find.byKey(const Key('slide_meta_extra_url_field')),
        'https://cdn.example.com/extra_3.jpg',
      );
      await tester.ensureVisible(find.byKey(const Key('slide_meta_add_extra_btn')));
      await tester.tap(find.byKey(const Key('slide_meta_add_extra_btn')));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('slide_extra_delete_2')));
      await tester.tap(find.byKey(const Key('slide_extra_delete_2')));
      await tester.pumpAndSettle();

      // Reorder extra_2 above extra_1
      await tester.ensureVisible(find.byKey(const Key('slide_extra_up_1')));
      await tester.tap(find.byKey(const Key('slide_extra_up_1')));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('slide_meta_save_btn')));
      await tester.tap(find.byKey(const Key('slide_meta_save_btn')));
      await tester.pumpAndSettle();

      // Summary badge updated on slide card
      expect(find.textContaining('+2 صور'), findsOneWidget);

      // Save campaign & verify round-trip serialization including legacy slide compatibility
      await tester.tap(find.text('حفظ كمسودة'));
      await tester.pumpAndSettle();

      expect(service.savedCampaign, isNotNull);
      final savedSlide = service.savedCampaign!.slides.first;
      expect(savedSlide.thumbnailUrl, 'https://cdn.example.com/thumb_ok.jpg');
      expect(savedSlide.extraImageUrls, [
        'https://cdn.example.com/extra_2.jpg',
        'https://cdn.example.com/extra_1.jpg',
      ]);

      final rehydrated = CampaignSlide.fromMap(savedSlide.toMap());
      expect(rehydrated.thumbnailUrl, savedSlide.thumbnailUrl);
      expect(rehydrated.extraImageUrls, savedSlide.extraImageUrls);

      // Legacy campaign without thumbnailUrl / extraImageUrls loads cleanly
      final legacySlide = CampaignSlide.fromMap(const {
        'id': 'legacy_1',
        'mediaType': 'image',
        'mediaUrl': 'https://cdn.example.com/legacy.jpg',
      });
      expect(legacySlide.thumbnailUrl, isNull);
      expect(legacySlide.extraImageUrls, isEmpty);
    });
  });
}
