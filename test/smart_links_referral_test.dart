import 'package:aqar/representatives/models/representative_models.dart';
import 'package:aqar/representatives/services/referral_context_service.dart';
import 'package:aqar/services/deep_link_service.dart';
import 'package:cloud_functions/cloud_functions.dart';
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

  group('H1 — Strict Server Verification & Pending Offline State', () {
    test('rejects non-existent code (valid: false) and does not persist it', () async {
      ReferralContextService.resolverOverride = (code, trackClick) async => {
        'valid': false,
      };
      final res = await ReferralContextService.captureReferralCode(
        'R-7K9P2',
        source: 'deep_link',
      );
      expect(res, isNull);
      expect(await ReferralContextService.getPendingReferral(), isNull);
    });

    test('rejects not-found, unimplemented, and permission-denied without saving', () async {
      for (final errCode in ['not-found', 'unimplemented', 'permission-denied']) {
        ReferralContextService.resetForTesting();
        SharedPreferences.setMockInitialValues({});
        ReferralContextService.resolverOverride = (code, trackClick) async {
          throw FirebaseFunctionsException(
            code: errCode,
            message: 'Simulated $errCode',
          );
        };
        final res = await ReferralContextService.captureReferralCode(
          'R-7K9P2',
          source: 'deep_link',
        );
        expect(res, isNull, reason: 'Must reject $errCode');
        expect(
          await ReferralContextService.getPendingReferral(),
          isNull,
          reason: 'Must not persist on $errCode',
        );
      }
    });

    test('preserves deep-link code as unverified pending ONLY on unavailable or deadline-exceeded', () async {
      for (final errCode in ['unavailable', 'deadline-exceeded']) {
        ReferralContextService.resetForTesting();
        SharedPreferences.setMockInitialValues({});
        ReferralContextService.resolverOverride = (code, trackClick) async {
          throw FirebaseFunctionsException(
            code: errCode,
            message: 'Simulated $errCode',
          );
        };
        final res = await ReferralContextService.captureReferralCode(
          'R-7K9P2',
          source: 'deep_link',
        );
        expect(res, isNotNull, reason: 'Transient $errCode preserves pending');
        expect(res?['verified'], isFalse);
        expect(res?['pendingVerification'], isTrue);
        expect(res?['representativeName'], '');
      }
    });

    test('never calls recordReferralAttribution while unverified and upgrades cleanly on re-verification', () async {
      final recordedPayloads = <Map<String, dynamic>>[];
      final resolveCalls = <bool>[];
      var online = false;

      ReferralContextService.resolverOverride = (code, trackClick) async {
        resolveCalls.add(trackClick);
        if (!online) {
          throw FirebaseFunctionsException(
            code: 'unavailable',
            message: 'Offline',
          );
        }
        return {
          'valid': true,
          'referralCode': 'R-7K9P2',
          'representativeName': 'سعد الراوي',
        };
      };
      ReferralContextService.attributionOverride = (payload) async {
        recordedPayloads.add(payload);
      };

      // 1. Capture while offline -> stored as unverified pending
      final pending = await ReferralContextService.captureReferralCode(
        'R-7K9P2',
        source: 'deep_link',
        trackClick: true,
      );
      expect(pending?['verified'], isFalse);

      // 2. Attempt attribution while still offline -> MUST NOT call backend
      final blocked =
          await ReferralContextService.attachPendingReferralToActivity(
        activityType: 'office',
        activityId: 'off_1',
      );
      expect(blocked, isFalse);
      expect(recordedPayloads, isEmpty);

      // 3. Network returns -> re-verify succeeds (trackClick=false) and upgrades
      online = true;
      final upgraded =
          await ReferralContextService.reverifyPendingReferralIfNeeded(
        force: true,
      );
      expect(upgraded?['verified'], isTrue);
      expect(upgraded?['representativeName'], 'سعد الراوي');
      expect(resolveCalls.last, isFalse);

      // 4. Subsequent reverify is a no-op (no duplicate requests)
      final countBefore = resolveCalls.length;
      await ReferralContextService.reverifyPendingReferralIfNeeded();
      expect(resolveCalls.length, countBefore);

      // 5. Attribution now succeeds ONCE and clears pending
      final ok = await ReferralContextService.attachPendingReferralToActivity(
        activityType: 'office',
        activityId: 'off_1',
      );
      final dup = await ReferralContextService.attachPendingReferralToActivity(
        activityType: 'office',
        activityId: 'off_1',
      );
      expect(ok, isTrue);
      expect(dup, isFalse);
      expect(recordedPayloads.length, 1);
    });

    testWidgets('hides verified badge and shows pending message when verified is false', (
      tester,
    ) async {
      ReferralContextService.resolverOverride = (code, trackClick) async {
        throw FirebaseFunctionsException(
          code: 'unavailable',
          message: 'Offline',
        );
      };

      await ReferralContextService.captureReferralCode(
        'R-7K9P2',
        source: 'deep_link',
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: ReferralAttributionBanner()),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('بانتظار التحقق من كود الإحالة عند توفر الاتصال'),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.hourglass_top_rounded), findsOneWidget);
      expect(find.byIcon(Icons.verified_outlined), findsNothing);
      expect(find.textContaining('تمت دعوتك عبر المندوب'), findsNothing);
    });
  });

  group('M1 — Logout & Guest Session Isolation', () {
    test('clears signed-in user referral on explicit logout so guest never inherits it', () async {
      String? activeUid = 'owner_A';
      ReferralContextService.currentUidOverride = () => activeUid;
      ReferralContextService.resolverOverride = (code, trackClick) async => {
        'valid': true,
        'referralCode': code,
        'representativeName': 'طارق الأنباري',
      };

      await ReferralContextService.captureReferralCode(
        'R-7K9P2',
        source: 'deep_link',
      );
      expect((await ReferralContextService.getPendingReferral())?['capturedForUid'], 'owner_A');

      // Explicit logout -> must clear owner_A's pending referral
      activeUid = null;
      await ReferralContextService.handleAuthUidChanged(null);
      expect(await ReferralContextService.getPendingReferral(), isNull);
    });

    test('preserves guest referral while guest remains signed out', () async {
      String? activeUid;
      ReferralContextService.currentUidOverride = () => activeUid;
      ReferralContextService.resolverOverride = (code, trackClick) async => {
        'valid': true,
        'referralCode': code,
        'representativeName': 'طارق الأنباري',
      };

      await ReferralContextService.captureReferralCode(
        'R-7K9P2',
        source: 'deep_link',
      );
      await ReferralContextService.handleAuthUidChanged(null);

      final stillThere = await ReferralContextService.getPendingReferral();
      expect(stillThere?['referralCode'], 'R-7K9P2');
      expect(stillThere?['capturedForUid'], isNull);
    });
  });

  group('L2 — RepresentativeProfile Official Code & QR/Link Consistency', () {
    test('unifies effectiveShortId with effectiveReferralLink when shortId and representativeCode differ', () {
      final dualCodeRep = RepresentativeProfile.fromMap('u3', {
        'uid': 'u3',
        'displayName': 'مندوب محدث',
        'shortId': 'R-7K9P2',
        'representativeCode': 'REP-99Q3ZR',
        'referralLink':
            'https://aysar93.github.io/aqar-pages/ref/?code=REP-99Q3ZR',
        'status': 'active',
      });
      expect(dualCodeRep.effectiveShortId, 'R-7K9P2');
      expect(
        dualCodeRep.effectiveReferralLink,
        'https://aysar93.github.io/aqar-anbar/ref/?code=R-7K9P2',
      );
      expect(
        dualCodeRep.effectiveReferralLink,
        endsWith('?code=${dualCodeRep.effectiveShortId}'),
      );

      final legacyOnlyRep = RepresentativeProfile.fromMap('u4', {
        'uid': 'u4',
        'displayName': 'مندوب قديم فقط',
        'representativeCode': 'REP-AB12CD',
        'referralLink': '',
        'status': 'active',
      });
      expect(legacyOnlyRep.effectiveShortId, 'REP-AB12CD');
      expect(
        legacyOnlyRep.effectiveReferralLink,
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
