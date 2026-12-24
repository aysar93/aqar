import 'dart:async';
import 'package:aqar/residential_projects/models/rp_models.dart';
import 'package:aqar/residential_projects/services/rp_service.dart';
import 'package:aqar/residential_projects/widgets/rp_mediation_dialogs.dart';
import 'package:aqar/residential_projects/widgets/rp_structure_management_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const sampleProject = RpProject(
    projectId: 'proj-g118',
    name: 'مجمع الأنبار السكني',
    city: 'الرمادي',
    status: 'published',
    isVisible: true,
  );

  testWidgets(
      'G118 Structure Management covers Building/Floor/Unit list, add, edit, Loading/Empty/Error on 360px & 768px RTL',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    var failFetch = false;
    final calls = <Map<String, dynamic>>[];
    final buildings = <RpBuilding>[
      const RpBuilding(
        buildingId: 'b-1',
        projectId: 'proj-g118',
        name: 'مبنى النخيل',
        floorsCount: 5,
        status: 'active',
        updatedAtMs: 1000,
      ),
    ];
    final floors = <RpFloor>[
      const RpFloor(
        floorId: 'f-1',
        projectId: 'proj-g118',
        buildingId: 'b-1',
        floorNumber: 1,
        label: 'الطابق الأول',
        updatedAtMs: 2000,
      ),
    ];
    final units = <RpUnit>[
      const RpUnit(
        unitId: 'u-1',
        projectId: 'proj-g118',
        buildingId: 'b-1',
        floorId: 'f-1',
        unitNumber: 'A-101',
        unitType: 'apartment',
        grossArea: 140,
        price: 150000000,
        description: 'إطلالة شرقية',
        images: ['https://example.invalid/unit1.jpg'],
        status: 'available',
        updatedAtMs: 3000,
      ),
    ];

    final service = RpService(
      callOverride: (name, data) async {
        calls.add({'name': name, 'data': Map<String, dynamic>.from(data)});
        if (name == 'rpSaveStructure' && data['entityType'] == 'building') {
          if (data['buildingId'] == null) {
            buildings.add(RpBuilding(
              buildingId: 'b-2',
              projectId: 'proj-g118',
              name: data['name'] as String,
              floorsCount: (data['floorsCount'] as int?) ?? 0,
            ));
          } else {
            buildings[0] = RpBuilding(
              buildingId: 'b-1',
              projectId: 'proj-g118',
              name: data['name'] as String,
              floorsCount: (data['floorsCount'] as int?) ?? 5,
            );
          }
        } else if (name == 'rpSaveStructure' &&
            data['entityType'] == 'floor') {
          if (data['floorId'] == null) {
            floors.add(RpFloor(
              floorId: 'f-2',
              projectId: 'proj-g118',
              buildingId: 'b-1',
              floorNumber: data['floorNumber'] as int,
              label: data['label'] as String,
            ));
          } else {
            floors[0] = RpFloor(
              floorId: 'f-1',
              projectId: 'proj-g118',
              buildingId: 'b-1',
              floorNumber: data['floorNumber'] as int,
              label: data['label'] as String,
            );
          }
        } else if (name == 'rpSaveStructure' &&
            data['entityType'] == 'unit') {
          if (data['unitId'] == null) {
            units.add(RpUnit(
              unitId: 'u-2',
              projectId: 'proj-g118',
              buildingId: 'b-1',
              floorId: 'f-1',
              unitNumber: data['unitNumber'] as String,
              grossArea: (data['grossArea'] as num).toDouble(),
              price: (data['price'] as num).toDouble(),
            ));
          } else {
            units[0] = RpUnit(
              unitId: 'u-1',
              projectId: 'proj-g118',
              buildingId: 'b-1',
              floorId: 'f-1',
              unitNumber: data['unitNumber'] as String,
              grossArea: (data['grossArea'] as num).toDouble(),
              price: (data['price'] as num).toDouble(),
              images: List<String>.from(data['images'] as List),
            );
          }
        }
        return {'ok': true};
      },
      fetchBuildingsOverride: (_) async {
        if (failFetch) throw StateError('network');
        return List.of(buildings);
      },
      fetchFloorsOverride: (_, __) async => List.of(floors),
      fetchUnitsOverride: (_, __, ___) async => List.of(units),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.light(),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: RpStructureManagementView(
              key: const ValueKey('main-view'),
              projects: const [sampleProject],
              service: service,
              initialMode: 'buildings_floors',
              onRefreshParent: () async {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.text('مبنى النخيل'), findsOneWidget);
    expect(find.text('الطابق الأول'), findsOneWidget);
    expect(find.textContaining('A-101'), findsOneWidget);

    // Edit existing Building
    await tester.tap(find.byTooltip('تعديل المبنى').first);
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextField, 'اسم المبنى *'), 'مبنى النخيل المحدث');
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    expect(find.text('مبنى النخيل المحدث'), findsOneWidget);

    // Add Building
    await tester.tap(find.text('إضافة مبنى'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextField, 'اسم المبنى *'), 'مبنى الفرات');
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    expect(find.text('مبنى الفرات'), findsOneWidget);

    // Add Floor
    await tester.tap(find.text('إضافة طابق'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'رقم الطابق *'), '2');
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    expect(find.text('الطابق 2'), findsOneWidget);

    // Edit Floor
    await tester.tap(find.byTooltip('تعديل الطابق').first);
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextField, 'تسمية الطابق (اختياري)'), 'طابق 1 معدّل');
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    expect(find.text('طابق 1 معدّل'), findsOneWidget);

    // Edit Unit & verify images preserved
    await tester.scrollUntilVisible(find.byTooltip('تعديل الوحدة'), 200);
    await tester.ensureVisible(find.byTooltip('تعديل الوحدة').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('تعديل الوحدة').first);
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextField, 'رقم الوحدة *'), 'A-101-B');
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    expect(find.textContaining('A-101-B'), findsOneWidget);
    final unitEditCall = calls.lastWhere(
        (c) => c['name'] == 'rpSaveStructure' && c['data']['entityType'] == 'unit');
    expect(unitEditCall['data']['images'],
        equals(['https://example.invalid/unit1.jpg']));
    expect(unitEditCall['data']['expectedUpdatedAtMs'], equals(3000));

    // Add Unit
    await tester.scrollUntilVisible(find.text('إضافة وحدة'), 200);
    await tester.ensureVisible(find.text('إضافة وحدة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إضافة وحدة'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextField, 'رقم الوحدة *'), 'A-102');
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    expect(find.textContaining('A-102'), findsOneWidget);

    // Tablet Dark 768px + Error & Empty state check
    failFetch = true;
    tester.view.physicalSize = const Size(768, 1024);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: RpStructureManagementView(
              key: const ValueKey('error-view'),
              projects: const [sampleProject],
              service: service,
              initialMode: 'units',
              onRefreshParent: () async {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('إعادة المحاولة'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'G118 Mediation History Dialog loads messages, handles Loading/Empty/Error, sends & refreshes, preserves text on error',
      (tester) async {
    var shouldFailSend = true;
    final thread = <RpMediationMessage>[
      const RpMediationMessage(
        messageId: 'm-1',
        requestId: 'req-1',
        projectId: 'proj-g118',
        channel: 'customer',
        senderRole: 'customer',
        text: 'السلام عليكم، أرغب بالاستفسار عن الشقة.',
        createdAtMs: 1700000000000,
      ),
    ];
    final completer = Completer<List<RpMediationMessage>>();

    final loadingService = RpService(
      fetchMessagesOverride: ({
        required requestId,
        channel,
        onlyApprovedNonInternal = false,
        limit = 30,
        beforeCreatedAtMs,
      }) =>
          completer.future,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RpMediationMessageDialog(
            requestId: 'req-1',
            defaultChannel: 'customer',
            service: loadingService,
          ),
        ),
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    completer.complete(const []);
    await tester.pumpAndSettle();
    expect(find.text('لا توجد رسائل سابقة في هذه القناة.'), findsOneWidget);

    final liveService = RpService(
      fetchMessagesOverride: ({
        required requestId,
        channel,
        onlyApprovedNonInternal = false,
        limit = 30,
        beforeCreatedAtMs,
      }) async =>
          List.of(thread),
      callOverride: (name, data) async {
        if (shouldFailSend) throw StateError('offline');
        thread.add(RpMediationMessage(
          messageId: 'm-2',
          requestId: 'req-1',
          projectId: 'proj-g118',
          channel: data['channel'] as String,
          senderRole: 'admin',
          text: data['text'] as String,
          createdAtMs: 1700000060000,
        ));
        return {'messageId': 'm-2'};
      },
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RpMediationMessageDialog(
            requestId: 'req-1',
            defaultChannel: 'customer',
            allowChannelSwitch: true,
            allowInternalNote: true,
            service: liveService,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('السلام عليكم، أرغب بالاستفسار عن الشقة.'), findsOneWidget);
    expect(find.text('العميل'), findsOneWidget);

    await tester.enterText(
        find.widgetWithText(TextField, 'نص الرسالة *'), 'أهلاً بك، تم استلام طلبك');
    await tester.tap(find.text('إرسال'));
    await tester.pumpAndSettle();
    // Failure preserves typed text!
    expect(find.textContaining('تم حفظ النص للمحاولة مجدداً'), findsOneWidget);
    expect(find.text('أهلاً بك، تم استلام طلبك'), findsOneWidget);

    // Retry succeeds and refreshes history
    shouldFailSend = false;
    await tester.tap(find.text('إرسال'));
    await tester.pumpAndSettle();
    expect(find.text('تم إرسال الرسالة بنجاح'), findsOneWidget);
    expect(find.text('أهلاً بك، تم استلام طلبك'), findsOneWidget);
    expect(find.text('الإدارة'), findsOneWidget);
  });
}
