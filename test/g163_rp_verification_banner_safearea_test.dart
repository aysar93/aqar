import 'package:aqar/residential_projects/models/rp_models.dart';
import 'package:aqar/residential_projects/screens/rp_projects_list_screen.dart';
import 'package:aqar/residential_projects/screens/rp_verification_screen.dart';
import 'package:aqar/residential_projects/services/rp_service.dart';
import 'package:aqar/residential_projects/widgets/rp_design_system.dart';
import 'package:aqar/widgets/banner_slider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeRpService extends RpService {
  _FakeRpService() : super();

  final List<Map<String, dynamic>> calls = [];

  @override
  Future<Map<String, dynamic>> manageVerification(
      Map<String, dynamic> payload) async {
    calls.add(payload);
    if (payload['action'] == 'list') {
      return {'items': const []};
    }
    return {'status': 'verified', 'isVerified': true};
  }
}

void main() {
  testWidgets(
      'G163 Banner Unification: RP Complexes uses Home BannerSlider with customTagLabel across Light/Dark/RTL',
      (tester) async {
    final banner = RpBanner(
      bannerId: 'b1',
      projectId: 'p1',
      title: 'مجمع الأنبار السكني',
      subtitle: 'وحدات سكنية فاخرة بالتقسيط',
      ctaText: 'استكشف المجمع',
      imageUrl: '',
      isActive: true,
      order: 1,
    );

    for (final brightness in [Brightness.light, Brightness.dark]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: RpProjectsListScreen(
              initialProjects: const [
                RpProject(
                  projectId: 'p1',
                  name: 'مجمع الأنبار السكني',
                  city: 'الرمادي',
                  status: 'published',
                  isVisible: true,
                ),
              ],
              initialBanners: [banner],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify shared Home BannerSlider is rendered with unified 'مجمع سكني' tag
      expect(find.byType(BannerSlider), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(BannerSlider),
          matching: find.text('مجمع سكني'),
        ),
        findsOneWidget,
      );
      expect(find.text('مجمع الأنبار السكني'), findsWidgets);
    }
  });

  testWidgets(
      'G163 Admin Direct Verification UI shows complexes without prior owner request and direct verify button',
      (tester) async {
    final fakeService = _FakeRpService();
    const project = RpProject(
      projectId: 'p_direct_1',
      name: 'مجمع بدون طلب مسبق',
      city: 'الرمادي',
      status: 'published',
      isVisible: true,
      verificationStatus: 'not_submitted',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RpAdminVerificationReviewView(
            service: fakeService,
            projects: const [project],
            onRefreshParent: () async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('مجمع بدون طلب مسبق'), findsOneWidget);
    expect(
      find.text('مصدر التوثيق: بدون طلب مسبق — متاح للتوثيق المباشر'),
      findsOneWidget,
    );
    expect(find.text('توثيق مباشر من الإدارة'), findsOneWidget);
    expect(find.text('طلب مستندات'), findsOneWidget);
    expect(find.text('رفض'), findsOneWidget);
  });

  testWidgets(
      'G163 SafeArea & Responsive widths (360 / 390 / 428 / 768): RpSafeBody keeps bottom Save button above Android nav bar and tappable',
      (tester) async {
    for (final width in [360.0, 390.0, 428.0, 768.0]) {
      bool tapped = false;
      const double navBarHeight = 48.0;
      const double screenHeight = 800.0;

      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(
            size: Size(width, screenHeight),
            padding: const EdgeInsets.only(bottom: navBarHeight),
            viewPadding: const EdgeInsets.only(bottom: navBarHeight),
          ),
          child: MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: Scaffold(
                appBar: AppBar(title: const Text('اختبار SafeArea')),
                body: RpSafeBody(
                  child: Builder(
                    builder: (ctx) => ListView(
                      padding: rpSafeScrollPadding(ctx),
                      children: [
                        const SizedBox(height: 900),
                        ElevatedButton(
                          key: const ValueKey('g163_save_btn'),
                          onPressed: () => tapped = true,
                          child: const Text('حفظ التعديلات'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.drag(find.byType(ListView), const Offset(0, -1000));
      await tester.pumpAndSettle();

      final btnRect = tester.getRect(find.byKey(const ValueKey('g163_save_btn')));
      // Must be strictly ABOVE the Android System Navigation Bar (screenHeight - navBarHeight = 752)
      expect(
        btnRect.bottom <= screenHeight - navBarHeight,
        isTrue,
        reason: 'Width $width: Save button bottom (${btnRect.bottom}) overlapped nav bar (${screenHeight - navBarHeight})',
      );

      await tester.tap(find.byKey(const ValueKey('g163_save_btn')));
      await tester.pump();
      expect(tapped, isTrue, reason: 'Width $width: Save button must be tappable');
    }
  });
}
