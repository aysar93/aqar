import 'dart:async';

import 'package:aqar/representatives/services/referral_context_service.dart';
import 'package:aqar/representatives/widgets/referral_status_overlay.dart';
import 'package:aqar/services/deep_link_service.dart';
import 'package:aqar/services/notification_navigation_service.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _buildHostApp({
  ThemeMode themeMode = ThemeMode.dark,
  bool disableAnimations = false,
  Widget? child,
}) {
  return MediaQuery(
    data: MediaQueryData(
      size: const Size(390, 844),
      disableAnimations: disableAnimations,
    ),
    child: MaterialApp(
      navigatorKey: NotificationNavigationService.navigatorKey,
      themeMode: themeMode,
      theme: ThemeData.light(useMaterial3: true),
      darkTheme: ThemeData.dark(useMaterial3: true),
      home: child ?? const Scaffold(body: Center(child: Text('Home'))),
    ),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ReferralContextService.resetForTesting();
    DeepLinkService.resetForTesting();
    ReferralStatusOverlay.resetForTesting();
  });

  tearDown(() {
    ReferralStatusOverlay.resetForTesting();
    ReferralContextService.resetForTesting();
    DeepLinkService.resetForTesting();
  });

  group('ReferralStatusOverlay — Animated Success & Error Modals', () {
    testWidgets('shows animated green success modal on verified code',
        (tester) async {
      await tester.pumpWidget(_buildHostApp());

      final shown = ReferralStatusOverlay.show(
        payload: ReferralStatusPayload.success(
          referralCode: 'R-7K9P2',
          representativeName: 'أحمد الأنباري',
          autoDismissDuration: const Duration(seconds: 5),
        ),
        overlayState:
            NotificationNavigationService.navigatorKey.currentState?.overlay,
      );
      expect(shown, isTrue);

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(
        find.byKey(const Key('referral_status_card_success')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('referral_glyph_success')),
        findsOneWidget,
      );
      expect(find.text('تم قبول كود الإحالة بنجاح'), findsOneWidget);
      expect(
        find.text('تم التحقق من الكود بنجاح، وأصبحت الإحالة مرتبطة بحسابك.'),
        findsOneWidget,
      );
      expect(find.text('R-7K9P2'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);

      ReferralStatusOverlay.dismiss(immediate: true);
      await tester.pump();
    });

    testWidgets('shows animated red error modal on rejected code',
        (tester) async {
      await tester.pumpWidget(_buildHostApp());

      ReferralStatusOverlay.show(
        payload: ReferralStatusPayload.error(
          referralCode: 'R-TEST99',
          autoDismissDuration: const Duration(seconds: 5),
        ),
        overlayState:
            NotificationNavigationService.navigatorKey.currentState?.overlay,
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(
        find.byKey(const Key('referral_status_card_error')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('referral_glyph_error')),
        findsOneWidget,
      );
      expect(find.text('كود الإحالة غير صحيح'), findsOneWidget);
      expect(
        find.text('يرجى التحقق من الكود والمحاولة مرة أخرى.'),
        findsOneWidget,
      );
      expect(find.byType(SnackBar), findsNothing);

      ReferralStatusOverlay.dismiss(immediate: true);
      await tester.pump();
    });

    testWidgets(
        'DeepLinkService shows loading -> error modal on rejected code (never success)',
        (tester) async {
      final completer = Completer<Map<String, dynamic>?>();
      ReferralContextService.resolverOverride = (code, trackClick) {
        return completer.future;
      };

      await tester.pumpWidget(_buildHostApp());

      final future = DeepLinkService.handleIncomingLink(
        'https://aysar93.github.io/aqar-anbar/ref/?code=R-TEST99',
      );
      await tester.pump();

      expect(
        find.byKey(const Key('referral_status_card_loading')),
        findsOneWidget,
      );
      expect(find.text('تم قبول كود الإحالة بنجاح'), findsNothing);

      completer.complete(null);
      final ok = await future;
      expect(ok, isFalse);

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(
        find.byKey(const Key('referral_status_card_loading')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('referral_status_card_error')),
        findsOneWidget,
      );
      expect(find.text('تم قبول كود الإحالة بنجاح'), findsNothing);

      ReferralStatusOverlay.dismiss(immediate: true);
      await tester.pump();
    });

    testWidgets(
        'transient network outage shows calm gold pending modal (never error X or success)',
        (tester) async {
      ReferralContextService.resolverOverride = (code, trackClick) async {
        throw FirebaseFunctionsException(
          code: 'unavailable',
          message: 'offline',
        );
      };

      await tester.pumpWidget(_buildHostApp());

      final ok = await DeepLinkService.handleIncomingLink(
        'https://aysar93.github.io/aqar-anbar/ref/?code=R-7K9P2',
      );
      expect(ok, isTrue);

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(
        find.byKey(const Key('referral_status_card_pending')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('referral_status_card_error')), findsNothing);
      expect(
        find.byKey(const Key('referral_status_card_success')),
        findsNothing,
      );

      ReferralStatusOverlay.dismiss(immediate: true);
      await tester.pump();
    });

    testWidgets('deduplicates consecutive identical overlays without stacking',
        (tester) async {
      await tester.pumpWidget(_buildHostApp());
      final overlay =
          NotificationNavigationService.navigatorKey.currentState?.overlay;

      final first = ReferralStatusOverlay.show(
        payload: ReferralStatusPayload.error(
          referralCode: 'R-TEST99',
          autoDismissDuration: const Duration(seconds: 5),
        ),
        overlayState: overlay,
      );
      final second = ReferralStatusOverlay.show(
        payload: ReferralStatusPayload.error(
          referralCode: 'R-TEST99',
          autoDismissDuration: const Duration(seconds: 5),
        ),
        overlayState: overlay,
      );

      expect(first, isTrue);
      expect(second, isFalse);

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(
        find.byKey(const Key('referral_status_card_error')),
        findsOneWidget,
      );

      ReferralStatusOverlay.dismiss(immediate: true);
      await tester.pump();
    });

    testWidgets('supports manual dismiss and clean auto-dismiss',
        (tester) async {
      await tester.pumpWidget(_buildHostApp());
      final overlay =
          NotificationNavigationService.navigatorKey.currentState?.overlay;

      ReferralStatusOverlay.show(
        payload: ReferralStatusPayload.success(
          referralCode: 'R-7K9P2',
          autoDismissDuration: const Duration(milliseconds: 800),
        ),
        overlayState: overlay,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(ReferralStatusOverlay.isShowing, isTrue);

      // Manual dismiss via OK button
      await tester.tap(find.byKey(const Key('referral_status_ok_btn')));
      await tester.pumpAndSettle();
      expect(ReferralStatusOverlay.isShowing, isFalse);

      // Auto-dismiss with distinct payload
      ReferralStatusOverlay.show(
        payload: ReferralStatusPayload.error(
          referralCode: 'R-TEST98',
          autoDismissDuration: const Duration(milliseconds: 500),
        ),
        overlayState: overlay,
      );
      await tester.pump();
      expect(ReferralStatusOverlay.isShowing, isTrue);

      await tester.pump(const Duration(milliseconds: 550));
      await tester.pumpAndSettle();
      expect(ReferralStatusOverlay.isShowing, isFalse);
    });

    testWidgets(
        'renders cleanly on narrow 320x568 screen in Light & Dark modes and Reduced Motion without overflow',
        (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        ReferralStatusOverlay.resetForTesting();
        await tester.pumpWidget(
          _buildHostApp(themeMode: mode, disableAnimations: true),
        );

        ReferralStatusOverlay.show(
          payload: ReferralStatusPayload.success(
            referralCode: 'REP-LONG1234',
            representativeName: 'مندوب عقارات الانبار الرسمي',
            autoDismissDuration: const Duration(seconds: 5),
          ),
          overlayState:
              NotificationNavigationService.navigatorKey.currentState?.overlay,
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const Key('referral_status_card_success')),
          findsOneWidget,
        );

        ReferralStatusOverlay.dismiss(immediate: true);
        await tester.pump();
      }
    });

    testWidgets('disposes safely if host widget is unmounted while animating',
        (tester) async {
      await tester.pumpWidget(_buildHostApp());
      ReferralStatusOverlay.show(
        payload: ReferralStatusPayload.success(
          referralCode: 'R-7K9P2',
          autoDismissDuration: const Duration(milliseconds: 400),
        ),
        overlayState:
            NotificationNavigationService.navigatorKey.currentState?.overlay,
      );
      await tester.pump(const Duration(milliseconds: 120));

      // Unmount entire tree while overlay timer & animations are active
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 600));
      expect(tester.takeException(), isNull);
    });
  });

  group('G12 — Repeat Link Handling & Loading Lifecycle Safety', () {
    testWidgets(
        'A & B: first valid link shows loading -> success; second open of same link never sticks on loading or calls server again',
        (tester) async {
      var resolveCalls = 0;
      ReferralContextService.resolverOverride = (code, trackClick) async {
        resolveCalls++;
        return {
          'valid': true,
          'referralCode': code,
          'representativeName': 'أحمد الأنباري',
        };
      };

      await tester.pumpWidget(_buildHostApp());

      // Attempt 1: Valid link -> loading -> success -> auto-dismiss
      final ok1 = await DeepLinkService.handleIncomingLink(
        'https://aysar93.github.io/aqar-anbar/ref/?code=R-7K9P2',
      );
      expect(ok1, isTrue);
      expect(resolveCalls, 1);

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(
        find.byKey(const Key('referral_status_card_success')),
        findsOneWidget,
      );
      expect(ReferralStatusOverlay.activeType, ReferralStatusType.success);

      // Let Attempt 1 auto-dismiss naturally
      await tester.pump(const Duration(milliseconds: 3600));
      await tester.pumpAndSettle();
      expect(ReferralStatusOverlay.isShowing, isFalse);

      // Attempt 2: Simulate user returning from website & tapping "Open App"
      // again (with query param order / case variation or after dedupe window).
      final ok2 = await DeepLinkService.handleIncomingLink(
        'https://aysar93.github.io/aqar-anbar/ref/?code=r-7k9p2',
      );
      expect(ok2, isTrue);
      // Server MUST NOT be called a second time for an already-verified code
      expect(resolveCalls, 1);

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Must NEVER stick on loading; displays calm already-linked info modal
      expect(
        find.byKey(const Key('referral_status_card_loading')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('referral_status_card_info')),
        findsOneWidget,
      );
      expect(find.text('كود الإحالة مسجّل مسبقاً'), findsOneWidget);

      // Auto-dismisses cleanly
      await tester.pump(const Duration(milliseconds: 3200));
      await tester.pumpAndSettle();
      expect(ReferralStatusOverlay.isShowing, isFalse);
    });

    testWidgets(
        'C & D: rapid duplicate opens & deduplicated terminal result never strand a loading overlay',
        (tester) async {
      await tester.pumpWidget(_buildHostApp());
      final overlay =
          NotificationNavigationService.navigatorKey.currentState?.overlay;

      // Show success once (populates _lastShownKey within dedupe window)
      ReferralStatusOverlay.show(
        payload: ReferralStatusPayload.success(
          referralCode: 'R-7K9P2',
          autoDismissDuration: const Duration(milliseconds: 200),
        ),
        overlayState: overlay,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      // Now simulate a loading overlay followed by a deduplicated identical success
      ReferralStatusOverlay.show(
        payload: ReferralStatusPayload.loading(referralCode: 'R-7K9P2'),
        overlayState: overlay,
      );
      await tester.pump();
      expect(ReferralStatusOverlay.activeType, ReferralStatusType.loading);

      final shown = ReferralStatusOverlay.show(
        payload: ReferralStatusPayload.success(referralCode: 'R-7K9P2'),
        overlayState: overlay,
      );
      expect(shown, isFalse);
      // CRITICAL: loading overlay MUST be dismissed, never left stranded!
      expect(ReferralStatusOverlay.isShowing, isFalse);
      await tester.pump();
      expect(
        find.byKey(const Key('referral_status_card_loading')),
        findsNothing,
      );
    });

    testWidgets(
        'E: new independent referral link after previous verified link runs cleanly',
        (tester) async {
      ReferralContextService.resolverOverride = (code, trackClick) async {
        return {
          'valid': true,
          'referralCode': code,
          'representativeName': 'مندوب $code',
        };
      };

      await tester.pumpWidget(_buildHostApp());

      await DeepLinkService.handleIncomingLink(
        'https://aysar93.github.io/aqar-anbar/ref/?code=R-7K9P2',
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 3600));
      await tester.pumpAndSettle();

      final okNew = await DeepLinkService.handleIncomingLink(
        'https://aysar93.github.io/aqar-anbar/ref/?code=R-8M4N5',
      );
      expect(okNew, isTrue);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(
        find.byKey(const Key('referral_status_card_success')),
        findsOneWidget,
      );
      expect(find.text('R-8M4N5'), findsOneWidget);

      ReferralStatusOverlay.dismiss(immediate: true);
      await tester.pump();
    });

    testWidgets(
        'G: late callback from operation 1 is ignored after operation 2 starts',
        (tester) async {
      final op1Completer = Completer<Map<String, dynamic>?>();
      final op2Completer = Completer<Map<String, dynamic>?>();

      ReferralContextService.resolverOverride = (code, trackClick) {
        if (code == 'R-7K9P2') return op1Completer.future;
        return op2Completer.future;
      };

      await tester.pumpWidget(_buildHostApp());

      final f1 = DeepLinkService.handleIncomingLink(
        'https://aysar93.github.io/aqar-anbar/ref/?code=R-7K9P2',
      );
      await tester.pump();

      final f2 = DeepLinkService.handleIncomingLink(
        'https://aysar93.github.io/aqar-anbar/ref/?code=R-9P3Q4',
      );
      await tester.pump();

      // Operation 2 finishes with error first
      op2Completer.complete(null);
      expect(await f2, isFalse);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        find.byKey(const Key('referral_status_card_error')),
        findsOneWidget,
      );

      // Now stale Operation 1 resolves late with success -> MUST be ignored!
      op1Completer.complete({
        'valid': true,
        'referralCode': 'R-7K9P2',
        'representativeName': 'قديم',
      });
      expect(await f1, isFalse);
      await tester.pump();
      expect(
        find.byKey(const Key('referral_status_card_success')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('referral_status_card_error')),
        findsOneWidget,
      );

      ReferralStatusOverlay.dismiss(immediate: true);
      await tester.pump();
    });

    testWidgets('H: referral link without code never enters loading state',
        (tester) async {
      await tester.pumpWidget(_buildHostApp());

      final ok = await DeepLinkService.handleIncomingLink(
        'https://aysar93.github.io/aqar-anbar/ref/',
      );
      expect(ok, isFalse);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(
        find.byKey(const Key('referral_status_card_loading')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('referral_status_card_info')),
        findsOneWidget,
      );
      expect(find.text('رابط الدعوة بدون كود'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 3400));
      await tester.pumpAndSettle();
      expect(ReferralStatusOverlay.isShowing, isFalse);
    });
  });
}
