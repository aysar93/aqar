import 'package:aqar/representatives/models/representative_models.dart';
import 'package:aqar/representatives/services/referral_context_service.dart';
import 'package:aqar/services/deep_link_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ReferralContextService.resetForTesting();
    DeepLinkService.resetForTesting();
  });

  tearDown(() {
    ReferralContextService.resetForTesting();
    DeepLinkService.resetForTesting();
  });

  group('DeepLinkService — Smart Links & Legacy Referral Parsing', () {
    test('parses official https://aysar93.github.io/aqar-anbar/ref/ formats', () {
      final t1 = DeepLinkService.parseLink(
        'https://aysar93.github.io/aqar-anbar/ref/?code=R-7K9P2',
      );
      expect(t1?.type, DeepLinkType.referral);
      expect(t1?.id, 'R-7K9P2');

      final t2 = DeepLinkService.parseLink(
        'https://aysar93.github.io/aqar-anbar/ref?code=r-7k9p2',
      );
      expect(t2?.type, DeepLinkType.referral);
      expect(t2?.id, 'R-7K9P2');

      final t3 = DeepLinkService.parseLink(
        'https://aysar93.github.io/aqar-anbar/ref/R-7K9P2',
      );
      expect(t3?.type, DeepLinkType.referral);
      expect(t3?.id, 'R-7K9P2');

      final legacy = DeepLinkService.parseLink(
        'https://aysar93.github.io/aqar-anbar/ref/?code=REP-AB12CD',
      );
      expect(legacy?.type, DeepLinkType.referral);
      expect(legacy?.id, 'REP-AB12CD');
    });

    test('preserves legacy aqar-pages/ref and aqar://ref custom scheme', () {
      final oldWeb = DeepLinkService.parseLink(
        'https://aysar93.github.io/aqar-pages/ref/?code=R-7K9P2',
      );
      expect(oldWeb?.type, DeepLinkType.referral);
      expect(oldWeb?.id, 'R-7K9P2');

      final customPath = DeepLinkService.parseLink('aqar://ref/R-7K9P2');
      expect(customPath?.type, DeepLinkType.referral);
      expect(customPath?.id, 'R-7K9P2');

      final customQuery =
          DeepLinkService.parseLink('aqar://ref?code=REP-998877');
      expect(customQuery?.type, DeepLinkType.referral);
      expect(customQuery?.id, 'REP-998877');
    });

    test('preserves existing property, office, booking, and venue deep links', () {
      expect(
        DeepLinkService.parseLink(
          'https://aysar93.github.io/aqar-pages/property/?id=prop_123',
        )?.type,
        DeepLinkType.property,
      );
      expect(
        DeepLinkService.parseLink(
          'https://aysar93.github.io/aqar-pages/office/?id=off_123',
        )?.type,
        DeepLinkType.office,
      );
      expect(
        DeepLinkService.parseLink(
          'https://aysar93.github.io/aqar-pages/booking/venue/?id=ven_123',
        )?.type,
        DeepLinkType.venue,
      );
      expect(
        DeepLinkService.parseLink('aqar://booking/bk_456')?.type,
        DeepLinkType.booking,
      );
    });

    test('rejects invalid codes, empty codes, non-HTTPS, and untrusted hosts', () {
      // Untrusted host (Open Redirect protection)
      expect(
        DeepLinkService.parseLink(
          'https://evil.example.com/aqar-anbar/ref/?code=R-7K9P2',
        ),
        isNull,
      );
      // HTTP instead of HTTPS
      expect(
        DeepLinkService.parseLink(
          'http://aysar93.github.io/aqar-anbar/ref/?code=R-7K9P2',
        ),
        isNull,
      );
      // Missing code
      expect(
        DeepLinkService.parseLink('https://aysar93.github.io/aqar-anbar/ref/'),
        isNull,
      );
      expect(
        DeepLinkService.isReferralEndpoint(
          'https://aysar93.github.io/aqar-anbar/ref/',
        ),
        isTrue,
      );
      // Ambiguous/disallowed characters in short code (0, O, 1, I, L)
      expect(
        DeepLinkService.parseLink(
          'https://aysar93.github.io/aqar-anbar/ref/?code=R-0O1IL',
        ),
        isNull,
      );
      // Injection / path traversal attempt
      expect(
        DeepLinkService.parseLink(
          'https://aysar93.github.io/aqar-anbar/ref/?code=../../evil',
        ),
        isNull,
      );
      // Unrelated path under /aqar-anbar/
      expect(
        DeepLinkService.parseLink(
          'https://aysar93.github.io/aqar-anbar/other/?code=R-7K9P2',
        ),
        isNull,
      );
    });
  });

  group('ReferralContextService — Persistence, Dedupe, Account Isolation', () {
    test('deduplicates repeated arrival of the same link without double clicks', () async {
      var resolveCalls = 0;
      ReferralContextService.resolverOverride = (code, trackClick) async {
        resolveCalls++;
        return {
          'valid': true,
          'referralCode': code,
          'representativeName': 'أحمد الأنباري',
        };
      };

      final first = await DeepLinkService.handleIncomingLink(
        'https://aysar93.github.io/aqar-anbar/ref/?code=R-7K9P2',
      );
      final second = await DeepLinkService.handleIncomingLink(
        'https://aysar93.github.io/aqar-anbar/ref/?code=R-7K9P2',
      );
      // Even a direct second capture call for the same pending code is deduped
      final third = await ReferralContextService.captureReferralCode(
        'R-7K9P2',
        source: 'deep_link',
        trackClick: true,
      );

      expect(first, isTrue);
      expect(second, isFalse);
      expect(third?['referralCode'], 'R-7K9P2');
      expect(resolveCalls, 1);
    });

    test('persists guest referral across restart and login, clears on account switch', () async {
      String? activeUid;
      ReferralContextService.currentUidOverride = () => activeUid;
      ReferralContextService.resolverOverride = (code, trackClick) async => {
        'valid': true,
        'referralCode': code,
        'representativeName': 'خالد الدليمي',
      };

      // 1. Captured while signed out (guest)
      final captured = await ReferralContextService.captureReferralCode(
        'R-7K9P2',
        source: 'deep_link',
      );
      expect(captured?['referralCode'], 'R-7K9P2');

      // 2. Simulate full app restart (clear in-memory cache, keep SharedPreferences)
      ReferralContextService.resetForTesting();
      ReferralContextService.currentUidOverride = () => activeUid;

      final afterRestart = await ReferralContextService.getPendingReferral();
      expect(afterRestart?['referralCode'], 'R-7K9P2');
      expect(afterRestart?['locked'], isTrue);

      // 3. Guest signs in as owner_A -> referral is preserved & bound to owner_A
      activeUid = 'owner_A';
      await ReferralContextService.handleAuthUidChanged('owner_A');
      final forOwnerA = await ReferralContextService.getPendingReferral();
      expect(forOwnerA?['referralCode'], 'R-7K9P2');
      expect(forOwnerA?['capturedForUid'], 'owner_A');

      // 4. Account switches to owner_B -> referral MUST be cleared
      activeUid = 'owner_B';
      await ReferralContextService.handleAuthUidChanged('owner_B');
      final forOwnerB = await ReferralContextService.getPendingReferral();
      expect(forOwnerB, isNull);
    });

    test('attaches pending referral once and clears it to prevent duplicate attribution', () async {
      final recordedPayloads = <Map<String, dynamic>>[];
      ReferralContextService.resolverOverride = (code, trackClick) async => {
        'valid': true,
        'referralCode': 'R-7K9P2',
        'representativeName': 'سعد الراوي',
      };
      ReferralContextService.attributionOverride = (payload) async {
        recordedPayloads.add(payload);
      };

      await ReferralContextService.captureReferralCode(
        'R-7K9P2',
        source: 'deep_link',
      );

      final firstAttach =
          await ReferralContextService.attachPendingReferralToActivity(
        activityType: 'chalet',
        activityId: 'venue_101',
      );
      final secondAttach =
          await ReferralContextService.attachPendingReferralToActivity(
        activityType: 'chalet',
        activityId: 'venue_101',
      );

      expect(firstAttach, isTrue);
      expect(secondAttach, isFalse);
      expect(recordedPayloads.length, 1);
      expect(recordedPayloads.first['referralCode'], 'R-7K9P2');
      expect(recordedPayloads.first['activityType'], 'chalet');
      expect(recordedPayloads.first['activityId'], 'venue_101');
      expect(await ReferralContextService.getPendingReferral(), isNull);
    });

    test('emits clear Arabic error feedback on invalid referral link', () async {
      String? lastMessage;
      bool? lastIsError;
      DeepLinkService.feedbackObserver = (msg, {bool isError = false}) {
        lastMessage = msg;
        lastIsError = isError;
      };

      final ok = await DeepLinkService.handleIncomingLink(
        'https://aysar93.github.io/aqar-anbar/ref/?code=R-0O1IL',
      );

      expect(ok, isFalse);
      expect(lastIsError, isTrue);
      expect(lastMessage, contains('غير صالح'));
    });
  });

  group('RepresentativeProfile — Official QR & Share URL Generation', () {
    test('always generates official aqar-anbar/ref URL while preserving short & legacy codes', () {
      final shortRep = RepresentativeProfile.fromMap('u1', {
        'uid': 'u1',
        'displayName': 'مندوب 1',
        'shortId': 'R-7K9P2',
        'representativeCode': 'R-7K9P2',
        'referralLink': 'https://aysar93.github.io/aqar-pages/ref/?code=R-7K9P2',
        'status': 'active',
      });
      expect(
        shortRep.effectiveReferralLink,
        'https://aysar93.github.io/aqar-anbar/ref/?code=R-7K9P2',
      );

      final legacyRep = RepresentativeProfile.fromMap('u2', {
        'uid': 'u2',
        'displayName': 'مندوب قديم',
        'representativeCode': 'REP-AB12CD',
        'referralLink':
            'https://aysar93.github.io/aqar-pages/ref/?code=REP-AB12CD',
        'status': 'active',
      });
      expect(
        legacyRep.effectiveReferralLink,
        'https://aysar93.github.io/aqar-anbar/ref/?code=REP-AB12CD',
      );
    });
  });

  group('ReferralAttributionBanner — Live Warm Start Widget Update', () {
    testWidgets('updates immediately when a Warm Start deep link arrives', (
      tester,
    ) async {
      ReferralContextService.resolverOverride = (code, trackClick) async => {
        'valid': true,
        'referralCode': code,
        'representativeName': 'عمر الفلوجي',
      };

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: ReferralAttributionBanner()),
        ),
      );
      await tester.pumpAndSettle();

      // Initially shows manual entry prompt
      expect(find.textContaining('هل تمت دعوتك عن طريق مندوب؟'), findsOneWidget);

      // Warm Start deep link arrives while screen is open
      await DeepLinkService.handleIncomingLink(
        'https://aysar93.github.io/aqar-anbar/ref/?code=R-7K9P2',
      );
      await tester.pumpAndSettle();

      // Banner switches live to verified read-only state
      expect(find.textContaining('عمر الفلوجي'), findsOneWidget);
      expect(find.text('R-7K9P2'), findsOneWidget);
    });
  });
}
