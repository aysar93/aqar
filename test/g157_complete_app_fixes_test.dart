import 'package:aqar/bookings/admin/booking_csv_export_service.dart';
import 'package:aqar/campaigns/models/campaign_model.dart';
import 'package:aqar/campaigns/widgets/interactive_story_campaign_card.dart';
import 'package:aqar/office/models/office_model.dart';
import 'package:aqar/office/widgets/office_card.dart';
import 'package:aqar/screens/admin/users_management_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('G157 Item 4: BookingCsvExportService computes real ledger amounts and summary row', () {
    final csv = BookingCsvExportService.generateLedgerCsv([
      {
        'id': 'L1',
        'bookingId': 'B100',
        'action': 'confirmPayment',
        'depositCollected': 50000,
        'platformCommission': 5000,
        'reference': 'REF-1',
        'actorUid': 'admin1',
      },
      {
        'id': 'L2',
        'bookingId': 'B101',
        'action': 'settleOwner',
        'ownerPaid': 45000,
        'reference': 'REF-2',
        'actorUid': 'admin1',
      },
    ]);
    expect(csv.startsWith(BookingCsvExportService.utf8Bom), isTrue);
    expect(csv, contains('"50000"'));
    expect(csv, contains('"45000"'));
    expect(csv, contains('"5000"'));
    expect(csv, contains('"الإجمالي"'));
    expect(csv, contains('"عدد السجلات: 2"'));
  });

  test('G157 Item 15: UsersManagementScreen.validateTargetAction allows Root Admin to revoke promoted admin and protects Root Admin', () {
    // Root Admin revoking promoted admin -> ALLOWED (null)
    expect(
      UsersManagementScreen.validateTargetAction(
        action: 'revoke_admin',
        targetUid: 'promoted1',
        targetIsAdmin: true,
        targetIsSuperAdmin: false,
        actorIsSuperAdmin: true,
        actorUid: 'root1',
      ),
      isNull,
    );

    // Promoted admin revoking promoted admin -> DENIED
    expect(
      UsersManagementScreen.validateTargetAction(
        action: 'revoke_admin',
        targetUid: 'promoted2',
        targetIsAdmin: true,
        targetIsSuperAdmin: false,
        actorIsSuperAdmin: false,
        actorUid: 'promoted1',
      ),
      isNotNull,
    );

    // Root Admin revoking another Root Admin -> DENIED
    expect(
      UsersManagementScreen.validateTargetAction(
        action: 'revoke_admin',
        targetUid: 'root2',
        targetIsAdmin: true,
        targetIsSuperAdmin: true,
        actorIsSuperAdmin: true,
        actorUid: 'root1',
      ),
      isNotNull,
    );

    // Root Admin revoking self -> DENIED
    expect(
      UsersManagementScreen.validateTargetAction(
        action: 'revoke_admin',
        targetUid: 'root1',
        targetIsAdmin: true,
        targetIsSuperAdmin: true,
        actorIsSuperAdmin: true,
        actorUid: 'root1',
      ),
      isNotNull,
    );
  });

  testWidgets('G157 Item 10: OfficeCard removes < arrow while keeping tap intact', (tester) async {
    var tapped = false;
    final office = OfficeModel(
      id: 'off1',
      ownerId: 'own1',
      name: 'مكتب الأندلس للعقارات',
      city: 'الرمادي',
      phone: '07800000000',
      description: 'مكتب عقاري معتمد',
      address: 'شارع 60',
      logoUrl: '',
      coverImageUrl: '',
      isVerified: true,
      propertiesCount: 12,
      followersCount: 30,
      rating: 4.8,
      reviewsCount: 5,
      createdAt: DateTime(2026, 1, 1),
      status: 'active',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: OfficeCard(
              office: office,
              onTap: () => tapped = true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.arrow_back_ios_new_rounded), findsNothing);
    await tester.tap(find.text('مكتب الأندلس للعقارات'));
    expect(tapped, isTrue);
  });

  testWidgets('G157 Items 12, 13, 14: Multi-image Story renders as ONE card without Play/Pause or < > arrows', (tester) async {
    final campaign = CampaignModel(
      id: 'story_multi_1',
      internalName: 'story_multi_1',
      type: CampaignType.values.first,
      title: 'قصة مجمعة',
      subtitle: 'عدة صور ضمن قصة واحدة',
      eyebrow: 'جديد',
      status: CampaignStatus.published,
      placement: CampaignPlacement.afterFeaturedProperties,
      themePreset: CampaignThemePreset.navyGold,
      playback: const CampaignPlaybackConfig(autoAdvance: false),
      slides: const [
        CampaignSlide(
          id: 's1',
          mediaType: CampaignMediaType.image,
          mediaUrl: '',
          title: 'الصورة الأولى',
        ),
        CampaignSlide(
          id: 's2',
          mediaType: CampaignMediaType.image,
          mediaUrl: '',
          title: 'الصورة الثانية',
        ),
      ],
    );

    expect(campaign.playback.tiltedCollage, isFalse);

    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: SingleChildScrollView(
              child: InteractiveStoryCampaignCard(campaign: campaign),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    // Item 12: Play/Pause button removed
    expect(find.byKey(const Key('campaign_pause_btn')), findsNothing);
    // Item 13: < and > navigation arrows removed
    expect(find.byKey(const Key('campaign_next_slide_btn')), findsNothing);
    expect(find.byKey(const Key('campaign_prev_slide_btn')), findsNothing);
    // Item 14: ONE story card containing multiple sequential slides
    expect(find.byType(InteractiveStoryCampaignCard), findsOneWidget);
  });
}
