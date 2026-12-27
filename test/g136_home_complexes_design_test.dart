import 'dart:async';
import 'package:aqar/residential_projects/models/rp_models.dart';
import 'package:aqar/residential_projects/services/rp_service.dart';
import 'package:aqar/residential_projects/widgets/rp_home_complexes_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
      'G136 HomeResidentialComplexesSection matches HorizontalPropertiesSection header, subtitle, indicator, and hide rules',
      (tester) async {
    final controller = StreamController<List<RpProject>>.broadcast();
    final service = RpService(callOverride: (_, __) async => {});

    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: SingleChildScrollView(
              child: HomeResidentialComplexesSection(
                overrideProjectsStream: controller.stream,
                serviceOverride: service,
              ),
            ),
          ),
        ),
      ),
    );

    // 1. Empty -> completely hidden
    controller.add(const []);
    await tester.pump();
    await tester.pump();
    expect(find.text('المجمعات السكنية'), findsNothing);
    expect(
      find.text('اكتشف المجمعات السكنية وتعرّف على وحداتها ومراحل إنشائها'),
      findsNothing,
    );
    expect(find.text('عرض الكل'), findsNothing);

    // 2. Single complex -> visible, indicator hidden (<= 1)
    controller.add(const [
      RpProject(
        projectId: 'p1',
        name: 'مجمع النور السكني',
        city: 'الرمادي',
        area: 'التأميم',
        startingPrice: 120000000,
        availableUnitsCount: 5,
        status: 'published',
        isVisible: true,
      ),
    ]);
    await tester.pump();
    await tester.pump();
    expect(find.text('المجمعات السكنية'), findsOneWidget);
    expect(
      find.text('اكتشف المجمعات السكنية وتعرّف على وحداتها ومراحل إنشائها'),
      findsOneWidget,
    );
    expect(find.text('عرض الكل'), findsOneWidget);
    expect(find.byType(PageView), findsOneWidget);
    // Indicator SizedBox(width: 46, height: 6) should NOT exist for 1 item
    expect(
      find.byWidgetPredicate(
          (w) => w is SizedBox && w.width == 46 && w.height == 6),
      findsNothing,
    );

    // 3. Multiple complexes -> indicator appears and reacts to PageView swipe
    controller.add(const [
      RpProject(
          projectId: 'p1',
          name: 'مجمع النور',
          status: 'published',
          isVisible: true),
      RpProject(
          projectId: 'p2',
          name: 'مجمع السلام',
          status: 'published',
          isVisible: true),
      RpProject(
          projectId: 'p3',
          name: 'مجمع الفرات',
          status: 'published',
          isVisible: true),
    ]);
    await tester.pump();
    await tester.pump();
    expect(
      find.byWidgetPredicate(
          (w) => w is SizedBox && w.width == 46 && w.height == 6),
      findsOneWidget,
    );

    final pageView = tester.widget<PageView>(find.byType(PageView));
    expect(pageView.controller?.page ?? 0, 0);
    await tester.drag(find.byType(PageView), const Offset(220, 0));
    await tester.pumpAndSettle();
    expect((pageView.controller?.page ?? 0) > 0, isTrue);

    // 4. Unpublish -> completely hidden again
    controller.add(const []);
    await tester.pump();
    await tester.pump();
    expect(find.text('المجمعات السكنية'), findsNothing);
    expect(tester.takeException(), isNull);

    await controller.close();
  });

  testWidgets(
      'G136 HomeResidentialComplexesSection renders cleanly across 360/390/428/768 RTL Light & Dark without overflow',
      (tester) async {
    final service = RpService(callOverride: (_, __) async => {});
    const projects = [
      RpProject(
        projectId: 'p1',
        name: 'مجمع النخيل السكني',
        city: 'الأنبار',
        area: 'الرمادي',
        startingPrice: 140000000,
        availableUnitsCount: 8,
        status: 'published',
        isVisible: true,
      ),
      RpProject(
        projectId: 'p2',
        name: 'مجمع الفرات السكني',
        city: 'الأنبار',
        area: 'الفلوجة',
        startingPrice: 165000000,
        availableUnitsCount: 6,
        status: 'published',
        isVisible: true,
      ),
    ];

    for (final width in [360.0, 390.0, 428.0, 768.0]) {
      for (final brightness in [Brightness.light, Brightness.dark]) {
        tester.view.physicalSize = Size(width, 844);
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness),
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: Scaffold(
                body: SingleChildScrollView(
                  child: HomeResidentialComplexesSection(
                    overrideProjectsStream: Stream.value(projects),
                    serviceOverride: service,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();
        expect(find.text('المجمعات السكنية'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    }
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}
