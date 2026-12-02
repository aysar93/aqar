import 'dart:async';

import 'package:aqar/screens/admin/admin_dashboard.dart';
import 'package:aqar/screens/admin/payment_account_settings_screen.dart';
import 'package:aqar/subscription/models/subscription_package_model.dart';
import 'package:aqar/subscription/payment_accounts.dart';
import 'package:aqar/subscription/screens/payment_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

SubscriptionPackageModel _samplePackage() {
  return const SubscriptionPackageModel(
    id: 'professional',
    name: 'الباقة الاحترافية',
    description: 'باقة مخصصة للمكاتب العقارية النشطة',
    price: 50000,
    currency: 'IQD',
    durationDays: 90,
    isActive: true,
    isFeatured: true,
    sortOrder: 1,
    maxProperties: 60,
    maxFeaturedProperties: 7,
    maxImagesPerProperty: 10,
    features: ['إضافة حتى 60 عقارًا'],
    statisticsEnabled: true,
    officeProfileEnabled: true,
    featuredPropertiesEnabled: true,
    featuredOfficeEnabled: true,
    verifiedBadgeEnabled: false,
    createdAt: null,
    updatedAt: null,
  );
}

void main() {
  testWidgets(
    'AdminDashboard -> PaymentAccountSettingsScreen manages QiCard, ZainCash & Manual Payment, persists edits, and reflects only in office subscription PaymentScreen',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var storedState = <String, dynamic>{
        'revision': 1,
        'methods': {
          'qicard': {'number': '7066135323', 'enabled': true},
          'zaincash': {'number': '07701234567', 'enabled': false},
          'manual': {'number': '07701112233', 'enabled': false},
        },
      };

      Future<Map<String, dynamic>> fakeCall(
        String name,
        Map<String, dynamic> data,
      ) async {
        if (name == 'getPaymentAccountSettings') {
          return {
            'revision': storedState['revision'],
            'methods': {
              'qicard': Map<String, dynamic>.from(
                storedState['methods']['qicard'] as Map,
              ),
              'zaincash': Map<String, dynamic>.from(
                storedState['methods']['zaincash'] as Map,
              ),
              'manual': Map<String, dynamic>.from(
                storedState['methods']['manual'] as Map,
              ),
            },
          };
        }
        if (name == 'savePaymentAccountSettings') {
          final methods = data['methods'] as Map<String, dynamic>;
          storedState = {
            'revision': (storedState['revision'] as int) + 1,
            'methods': {
              'qicard': Map<String, dynamic>.from(methods['qicard'] as Map),
              'zaincash': Map<String, dynamic>.from(methods['zaincash'] as Map),
              'manual': Map<String, dynamic>.from(methods['manual'] as Map),
            },
          };
          return {'ok': true};
        }
        throw UnimplementedError('Unexpected call: $name');
      }

      await tester.pumpWidget(
        MaterialApp(
          home: AdminDashboard(
            paymentSettingsCallOverride: fakeCall,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Entry exists in AdminDashboard
      await tester.scrollUntilVisible(
        find.text('إدارة حسابات الدفع'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('إدارة حسابات الدفع'), findsOneWidget);

      // 2. Tap opens PaymentAccountSettingsScreen with all 3 independent cards
      await tester.tap(find.text('إدارة حسابات الدفع'));
      await tester.pumpAndSettle();

      expect(find.text('حسابات الدفع المشتركة'), findsOneWidget);
      expect(find.text('كي (Ki / Qi)'), findsOneWidget);
      expect(find.text('زين كاش (Zain Cash)'), findsOneWidget);
      expect(find.text('التسليم اليدوي (لاشتراكات المكاتب فقط)'), findsOneWidget);

      // 3. Edit QiCard, ZainCash, and Manual phone & enable ZainCash and Manual
      final fields = find.byType(TextField);
      expect(fields, findsNWidgets(3));
      await tester.enterText(fields.at(0), '7066135399');
      await tester.enterText(fields.at(1), '07709998877');
      await tester.enterText(fields.at(2), '07705554433');

      final switches = find.byType(SwitchListTile);
      expect(switches, findsNWidgets(3));
      await tester.ensureVisible(switches.at(1));
      await tester.tap(switches.at(1));
      await tester.ensureVisible(switches.at(2));
      await tester.tap(switches.at(2));
      await tester.pumpAndSettle();

      // Save via card save button
      await tester.ensureVisible(find.text('حفظ التسليم اليدوي'));
      await tester.tap(find.text('حفظ التسليم اليدوي'));
      await tester.pumpAndSettle();
      expect(find.text('تم حفظ حسابات الدفع'), findsWidgets);

      // 4. Reopen from AdminDashboard and verify all 3 persisted
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('إدارة حسابات الدفع'));
      await tester.pumpAndSettle();

      expect(find.text('7066135399'), findsOneWidget);
      expect(find.text('07709998877'), findsOneWidget);
      expect(find.text('07705554433'), findsOneWidget);
      expect(tester.widget<SwitchListTile>(switches.at(0)).value, isTrue);
      expect(tester.widget<SwitchListTile>(switches.at(1)).value, isTrue);
      expect(tester.widget<SwitchListTile>(switches.at(2)).value, isTrue);

      // 5. Bookings parser MUST NOT include manual; Subscription parser MUST include all 3
      final bookingAccounts = SubscriptionPaymentAccounts.parse(storedState);
      expect(bookingAccounts.keys, ['qicard', 'zaincash']);

      final subAccounts =
          SubscriptionPaymentAccounts.parse(storedState, includeManual: true);
      expect(subAccounts.keys, ['qicard', 'zaincash', 'manual']);
      expect(subAccounts['manual']['number'], '07705554433');

      // 6. Office subscription PaymentScreen displays manual option, admin phone, and validates user phone
      final controller = StreamController<Map<String, dynamic>>();
      addTearDown(controller.close);

      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          home: PaymentScreen(
            officeId: 'office_1',
            ownerUid: 'owner_1',
            package: _samplePackage(),
            accountsStream: controller.stream,
          ),
        ),
      );
      controller.add(subAccounts);
      await tester.pumpAndSettle();

      expect(find.text('كي'), findsOneWidget);
      expect(find.text('زين كاش'), findsOneWidget);
      expect(find.text('تسليم يدوي'), findsOneWidget);

      await tester.tap(find.text('تسليم يدوي'));
      await tester.pumpAndSettle();

      // Admin coordination phone is displayed
      expect(find.text('رقم هاتف الإدارة للتنسيق'), findsOneWidget);
      expect(find.text('07705554433'), findsOneWidget);

      // Attempting manual submit without user contact phone is blocked
      await tester.scrollUntilVisible(
        find.text('إرسال طلب التسليم اليدوي'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('إرسال طلب التسليم اليدوي'));
      await tester.pump();
      expect(find.text('يرجى إدخال رقم الهاتف للتواصل معك'), findsOneWidget);

      // Disabling manual hides it from PaymentScreen
      controller.add(bookingAccounts);
      await tester.pumpAndSettle();
      expect(find.text('تسليم يدوي'), findsNothing);
    },
  );

  testWidgets(
    'PaymentAccountSettingsScreen blocks unauthorized non-admin access and disables save',
    (tester) async {
      Future<Map<String, dynamic>> unauthorizedCall(
        String name,
        Map<String, dynamic> data,
      ) async {
        throw Exception('permission-denied');
      }

      await tester.pumpWidget(
        MaterialApp(
          home: PaymentAccountSettingsScreen(call: unauthorizedCall),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('تعذر تحميل الحسابات؛ يلزم مدير مخوّل.'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('حفظ حسابات الدفع'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      final saveButton = tester.widget<ButtonStyleButton>(
        find.ancestor(
          of: find.text('حفظ حسابات الدفع'),
          matching: find.bySubtype<FilledButton>(),
        ),
      );
      expect(saveButton.onPressed, isNull);
    },
  );
}
