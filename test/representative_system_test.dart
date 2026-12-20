import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:aqar/representatives/models/representative_models.dart';
import 'package:aqar/representatives/services/referral_context_service.dart';
import 'package:aqar/representatives/widgets/rep_ui_kit.dart';
import 'package:aqar/services/deep_link_service.dart';

double _contrastRatio(Color fg, Color bg) {
  double lum(Color c) {
    double ch(double v) =>
        v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
    return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
  }

  final l1 = lum(fg);
  final l2 = lum(bg);
  final hi = math.max(l1, l2);
  final lo = math.min(l1, l2);
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  group('Representatives Models, RTL & Formatting', () {
    test('formats IQD currency and dates consistently', () {
      expect(formatIqd(5000), '5,000 د.ع');
      expect(formatIqd(7500), '7,500 د.ع');
      expect(formatIqd(10000), '10,000 د.ع');
      expect(formatIqd(1250000), '1,250,000 د.ع');
      expect(formatRepDate(DateTime(2026, 12, 13)), '2026/12/13');
      expect(formatRepDate(null), '—');
    });

    test('maps Arabic labels for activity types, lead statuses, and commissions', () {
      expect(activityTypeLabelAr('office'), 'مكتب عقاري');
      expect(activityTypeLabelAr('chalet'), 'شاليه');
      expect(activityTypeLabelAr('farm'), 'مزرعة');
      expect(activityTypeLabelAr('hall'), 'قاعة مناسبات');
      expect(leadStatusLabelAr('published'), 'منشور');
      expect(commissionStatusLabelAr('Eligible'), 'مستحقة');
      expect(commissionStatusLabelAr('Paid'), 'مدفوعة');
      expect(repStatusLabelAr('suspended'), 'موقوف مؤقتاً');
    });

    test('parses referral deep links (custom scheme and HTTPS)', () {
      final t1 = DeepLinkService.parseLink('aqar://ref/REP-AB12CD');
      expect(t1?.type, DeepLinkType.referral);
      expect(t1?.id, 'REP-AB12CD');

      final t2 = DeepLinkService.parseLink(
        'https://aysar93.github.io/aqar-pages/ref/?code=rep-xy99zz',
      );
      expect(t2?.type, DeepLinkType.referral);
      expect(t2?.id, 'REP-XY99ZZ');

      final t3 = DeepLinkService.parseLink(
        'https://aysar93.github.io/aqar-pages/ref/?code=r-7k9p2',
      );
      expect(t3?.type, DeepLinkType.referral);
      expect(t3?.id, 'R-7K9P2');

      expect(repInitials('أحمد العاني'), 'أا');
      expect(attributionStatusLabelAr('needs_info'), 'يحتاج معلومات إضافية');
      expect(repStatusLabelAr('pending_activation'), 'بانتظار التفعيل');
    });
  });

  group('WCAG Contrast & Editorial UI Kit (Light & Dark Modes)', () {
    testWidgets('RepPalette achieves WCAG AA >= 4.5:1 contrast in Light AND Dark modes', (
      tester,
    ) async {
      for (final brightness in [Brightness.light, Brightness.dark]) {
        late RepPalette p;
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness),
            home: Builder(
              builder: (ctx) {
                p = RepPalette.of(ctx);
                return const SizedBox.shrink();
              },
            ),
          ),
        );
        expect(
          _contrastRatio(p.textPrimary, p.surface),
          greaterThanOrEqualTo(7.0),
          reason: 'Primary text must be AAA legible in $brightness',
        );
        expect(
          _contrastRatio(p.textSecondary, p.surface),
          greaterThanOrEqualTo(4.5),
          reason: 'Secondary text must be AA legible in $brightness',
        );
        expect(
          _contrastRatio(p.goldText, p.surface),
          greaterThanOrEqualTo(4.5),
          reason: 'Gold text on surface must be AA legible in $brightness',
        );
      }
    });

    testWidgets('LtrTokenText renders phone/code LTR inside RTL parent', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(body: Center(child: LtrTokenText('REP-884422'))),
          ),
        ),
      );
      expect(find.text('REP-884422'), findsOneWidget);
      final dir = tester.widget<Directionality>(
        find
            .ancestor(
              of: find.text('REP-884422'),
              matching: find.byType(Directionality),
            )
            .first,
      );
      expect(dir.textDirection, TextDirection.ltr);
    });

    testWidgets(
      'ReferralAttributionBanner renders owner guidance & manual code in Dark Mode without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        SharedPreferences.setMockInitialValues({});
        await ReferralContextService.clearPendingReferral();
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(),
            home: const Scaffold(
              body: Padding(
                padding: EdgeInsets.all(12),
                child: ReferralAttributionBanner(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('هل تمت دعوتك عن طريق مندوب؟ (اختياري)'), findsOneWidget);
        expect(find.text('تأكيد'), findsOneWidget);
        expect(find.textContaining('المندوب لا ينشئ الحساب'), findsOneWidget);
      },
    );

    testWidgets(
      'Editorial UI Kit renders Tariff, EmptyState CTA, and ErrorState Retry cleanly on 360px screen',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        bool ctaTapped = false;
        bool retryTapped = false;

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(),
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: Scaffold(
                body: ListView(
                  padding: const EdgeInsets.all(12),
                  children: [
                    const RepSectionHeader(
                      title: 'تعرفة العمولات',
                      subtitle: 'القيم المعتمدة للأنشطة الأربعة',
                    ),
                    const RepTariffCard(),
                    RepEmptyState(
                      icon: Icons.storefront_outlined,
                      title: 'لا توجد بيانات',
                      description: 'ابدأ بإضافة أول عميل محتمل',
                      actionLabel: 'إضافة عميل',
                      onAction: () => ctaTapped = true,
                    ),
                    RepErrorState(
                      message: 'فشل مؤقت',
                      onRetry: () => retryTapped = true,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('5,000 د.ع'), findsOneWidget);
        expect(find.textContaining('7,500 د.ع'), findsNWidgets(2));
        expect(find.textContaining('10,000 د.ع'), findsOneWidget);

        await tester.ensureVisible(find.text('إضافة عميل'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('إضافة عميل'));
        expect(ctaTapped, isTrue);

        await tester.scrollUntilVisible(
          find.text('إعادة المحاولة'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('إعادة المحاولة'));
        expect(retryTapped, isTrue);
      },
    );

    testWidgets(
      'RepThemeScope prevents infinite-width crash when AppTheme has double.infinity ElevatedButton minimumSize',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark().copyWith(
              elevatedButtonTheme: ElevatedButtonThemeData(
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 58),
                ),
              ),
            ),
            home: RepThemeScope(
              child: Directionality(
                textDirection: TextDirection.rtl,
                child: Scaffold(
                  body: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      RepSectionHeader(
                        title: 'إدارة المناطق الجغرافية',
                        subtitle: 'اختبار زر ElevatedButton داخل Row',
                        trailing: ElevatedButton.icon(
                          onPressed: () {},
                          icon: const Icon(Icons.add_location_alt_outlined),
                          label: const Text('إضافة منطقة'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('إدارة المناطق الجغرافية'), findsOneWidget);
        expect(find.text('إضافة منطقة'), findsOneWidget);
      },
    );

    testWidgets(
      'G24 — showRepDialog with RepControllersScope safely disposes TextField controller after exit transition without _dependents.isEmpty crash',
      (tester) async {
        String capturedReason = '';
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(),
            home: RepThemeScope(
              child: Directionality(
                textDirection: TextDirection.rtl,
                child: Scaffold(
                  body: Builder(
                    builder: (ctx) => ElevatedButton(
                      onPressed: () async {
                        final ctrl = TextEditingController();
                        final ok = await showRepDialog<bool>(
                          context: ctx,
                          controllers: [ctrl],
                          builder: (dCtx) => Directionality(
                            textDirection: TextDirection.rtl,
                            child: AlertDialog(
                              content: TextField(controller: ctrl),
                              actions: [
                                ElevatedButton(
                                  onPressed: () {
                                    capturedReason = ctrl.text.trim();
                                    Navigator.pop(dCtx, true);
                                  },
                                  child: const Text('تأكيد الرفض'),
                                ),
                              ],
                            ),
                          ),
                        );
                        if (ok == true && ctx.mounted) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            const SnackBar(content: Text('تم الرفض بنجاح')),
                          );
                        }
                      },
                      child: const Text('رفض'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('رفض'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'سبب تجريبي');
        await tester.tap(find.text('تأكيد الرفض'));
        await tester.pumpAndSettle();
        expect(capturedReason, 'سبب تجريبي');
        expect(tester.takeException(), isNull);
      },
    );
  });
}
