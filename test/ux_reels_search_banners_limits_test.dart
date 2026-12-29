import 'package:aqar/banners/banner_model.dart';
import 'package:aqar/screens/admin/property_publish_limits_screen.dart';
import 'package:aqar/screens/admin/widgets/search_bar_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('BannerModel.effectiveCtaText returns null for null/empty/whitespace and preserves custom label', () {
    final nullCta = BannerModel(
      id: 'b1',
      title: 'T',
      subtitle: 'S',
      ctaText: null,
      imageUrl: 'https://example.com/a.jpg',
      type: 'property',
      targetId: 'p1',
      isActive: true,
      order: 1,
    );
    expect(nullCta.effectiveCtaText, isNull);
    expect(nullCta.toMap()['ctaText'], isNull);

    final blankCta = BannerModel(
      id: 'b2',
      title: 'T',
      subtitle: 'S',
      ctaText: '   ',
      imageUrl: 'https://example.com/a.jpg',
      type: 'property',
      targetId: 'p1',
      isActive: true,
      order: 2,
    );
    expect(blankCta.effectiveCtaText, isNull);

    final customCta = BannerModel(
      id: 'b3',
      title: 'T',
      subtitle: 'S',
      ctaText: '  احجز الآن  ',
      imageUrl: 'https://example.com/a.jpg',
      type: 'chalet',
      targetId: 'v1',
      isActive: true,
      order: 3,
    );
    expect(customCta.effectiveCtaText, 'احجز الآن');
    expect(customCta.toMap()['ctaText'], 'احجز الآن');
  });

  testWidgets('SearchBarWidget keeps focus across multi-character typing and clear button in RTL', (tester) async {
    final controller = TextEditingController();
    final focusNode = FocusNode();
    var lastQuery = '';

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.light(),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Column(
              children: [
                SearchBarWidget(
                  controller: controller,
                  focusNode: focusNode,
                  hintText: 'ابحث هنا',
                  onChanged: (v) => setState(() => lastQuery = v),
                ),
                Text('q:$lastQuery'),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(focusNode.hasFocus, isTrue);

    await tester.enterText(find.byType(TextField), 'ع');
    await tester.pump();
    expect(focusNode.hasFocus, isTrue);
    expect(lastQuery, 'ع');

    await tester.enterText(find.byType(TextField), 'عقار الرمادي');
    await tester.pump();
    expect(focusNode.hasFocus, isTrue);
    expect(lastQuery, 'عقار الرمادي');
    expect(find.byIcon(Icons.clear_rounded), findsOneWidget);

    await tester.tap(find.byIcon(Icons.clear_rounded));
    await tester.pump();
    expect(controller.text, isEmpty);
    expect(focusNode.hasFocus, isTrue);

    controller.dispose();
    focusNode.dispose();
  });

  testWidgets('PropertyPublishLimitsScreen renders in Light & Dark RTL on 360px without overflow', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final brightness in [Brightness.light, Brightness.dark]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: PropertyPublishLimitsScreen(
            callOverride: (name, payload) async => {
              'globalPolicy': {
                'enabled': true,
                'dailyLimit': 2,
                'activeLimit': null,
              },
              'overrides': [
                {'uid': 'user_1', 'unlimited': false, 'dailyLimit': 5},
              ],
              'auditLogs': [
                {'action': 'update_global_policy', 'actorUid': 'admin_1'},
              ],
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('إدارة حدود نشر العقارات'), findsOneWidget);
      expect(find.text('السياسة العامة: مفعّلة'), findsOneWidget);
      expect(find.textContaining('مستثناة بالكامل'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });
}
