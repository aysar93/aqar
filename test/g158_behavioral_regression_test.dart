import 'package:aqar/providers/app_settings_provider.dart';
import 'package:aqar/screens/onboarding/premium_splash.dart';
import 'package:aqar/screens/property_details.dart';
import 'package:aqar/widgets/property_video_fullscreen_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
      'G158 Item 7 & 8: Typing full Arabic sentence preserves focus, tap-outside unfocuses without losing text, tap second field transfers focus',
      (tester) async {
    final searchCtrl = TextEditingController();
    final secondCtrl = TextEditingController();
    final searchFocus = FocusNode();
    final secondFocus = FocusNode();
    var rebuilds = 0;

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (event) {
            final currentFocus = FocusManager.instance.primaryFocus;
            if (currentFocus == null) return;
            final focusContext = currentFocus.context;
            if (focusContext != null) {
              final renderObject = focusContext.findRenderObject();
              if (renderObject is RenderBox && renderObject.hasSize) {
                final topLeft = renderObject.localToGlobal(Offset.zero);
                final rect = topLeft & renderObject.size;
                if (rect.contains(event.position)) return;
              }
            }
            currentFocus.unfocus();
          },
          child: Directionality(textDirection: TextDirection.rtl, child: child!),
        ),
        home: StatefulBuilder(
          builder: (context, setState) {
            return Scaffold(
              body: Column(
                children: [
                  const SizedBox(height: 40, child: Center(child: Text('مساحة فارغة'))),
                  TextField(
                    key: const Key('g158_search_field'),
                    controller: searchCtrl,
                    focusNode: searchFocus,
                    onChanged: (_) => setState(() => rebuilds++),
                  ),
                  TextField(
                    key: const Key('g158_second_field'),
                    controller: secondCtrl,
                    focusNode: secondFocus,
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );

    // Tap search field and type multi-character Arabic sentence
    await tester.tap(find.byKey(const Key('g158_search_field')));
    await tester.pump();
    expect(searchFocus.hasFocus, isTrue);

    await tester.enterText(find.byKey(const Key('g158_search_field')), 'ع');
    await tester.pump();
    expect(searchFocus.hasFocus, isTrue);

    await tester.enterText(
      find.byKey(const Key('g158_search_field')),
      'عقار الرمادي 123',
    );
    await tester.pump();
    expect(searchFocus.hasFocus, isTrue);
    expect(searchCtrl.text, 'عقار الرمادي 123');
    expect(rebuilds, greaterThanOrEqualTo(2));

    // Tap outside -> unfocuses cleanly without losing text
    await tester.tap(find.text('مساحة فارغة'));
    await tester.pump();
    expect(searchFocus.hasFocus, isFalse);
    expect(searchCtrl.text, 'عقار الرمادي 123');

    // Tap second field -> focus transfers cleanly
    await tester.tap(find.byKey(const Key('g158_second_field')));
    await tester.pump();
    expect(secondFocus.hasFocus, isTrue);
    expect(searchFocus.hasFocus, isFalse);

    searchCtrl.dispose();
    secondCtrl.dispose();
    searchFocus.dispose();
    secondFocus.dispose();
  });

  testWidgets(
      'G158 Item 6: PropertyGalleryVideoItem renders unobstructed "مشاهدة كاملة" button and opens PropertyVideoFullscreenScreen on tap',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: SizedBox(
              height: 360,
              width: 390,
              child: PropertyGalleryVideoItem(
                videoUrl: 'https://example.com/sample.mp4',
                thumbnailUrl: '',
                isCurrentSlide: true,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    final fsBtn = find.byKey(const Key('property_video_fullscreen_btn'));
    expect(fsBtn, findsOneWidget);
    expect(find.text('مشاهدة كاملة'), findsOneWidget);

    // Verify button is positioned in lower area (clear of top status bar & top action buttons)
    final btnTop = tester.getTopLeft(fsBtn).dy;
    expect(btnTop, greaterThan(200));

    // Tap "مشاهدة كاملة" -> pushes PropertyVideoFullScreen
    await tester.tap(fsBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(PropertyVideoFullScreen), findsOneWidget);
  });

  testWidgets(
      'G158 Item 11: AppSettingsProvider restores cached logoUrl from SharedPreferences and PremiumSplash renders cleanly',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'app_theme_mode': 'dark',
      'cached_app_logo_url': 'https://example.com/custom-logo.png',
      'cached_app_name': 'عقارات الانبار',
    });

    final provider = AppSettingsProvider();
    // Load cached prefs (cloud call fails gracefully in test env without Firebase)
    await provider.loadSettings();
    expect(provider.logoUrl, 'https://example.com/custom-logo.png');

    await tester.pumpWidget(
      ChangeNotifierProvider<AppSettingsProvider>.value(
        value: provider,
        child: const MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: PremiumSplash(animation: AlwaysStoppedAnimation(1.0)),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('عقارات الانبار'), findsOneWidget);
  });
}
