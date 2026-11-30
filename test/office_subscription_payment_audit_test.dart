import 'dart:async';

import 'package:aqar/subscription/models/subscription_package_model.dart';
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
    'PaymentScreen shows QiCard & ZainCash, switches instructions, and blocks empty receipt submission',
    (tester) async {
      final controller = StreamController<Map<String, dynamic>>();
      addTearDown(controller.close);

      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: PaymentScreen(
              officeId: 'office_1',
              ownerUid: 'owner_1',
              package: _samplePackage(),
              accountsStream: controller.stream,
            ),
          ),
        ),
      );

      controller.add({
        'qicard': {'number': '7066135323', 'enabled': true},
        'zaincash': {'number': '07701234567', 'enabled': true},
      });
      await tester.pumpAndSettle();

      // Package summary
      expect(find.text('الباقة الاحترافية'), findsOneWidget);

      // Both payment methods appear
      expect(find.text('كي'), findsOneWidget);
      expect(find.text('زين كاش'), findsOneWidget);

      // Default is qicard -> shows QiCard number and QiCard instruction
      expect(find.text('7066135323'), findsOneWidget);
      expect(find.textContaining('تطبيق خدمات كي'), findsOneWidget);

      // Switch to zaincash -> shows ZainCash number and ZainCash instruction
      await tester.tap(find.text('زين كاش'));
      await tester.pumpAndSettle();
      expect(find.text('07701234567'), findsOneWidget);
      expect(find.textContaining('تطبيق زين كاش'), findsOneWidget);

      // Attempting to submit without receipt is blocked with validation message
      await tester.scrollUntilVisible(
        find.text('إرسال طلب الدفع'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('إرسال طلب الدفع'));
      await tester.pump();
      expect(find.text('يرجى رفع صورة إيصال التحويل أولًا'), findsOneWidget);
    },
  );

  testWidgets(
    'PaymentScreen disables submit when no payment accounts are configured',
    (tester) async {
      final controller = StreamController<Map<String, dynamic>>();
      addTearDown(controller.close);

      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: PaymentScreen(
              officeId: 'office_1',
              ownerUid: 'owner_1',
              package: _samplePackage(),
              accountsStream: controller.stream,
            ),
          ),
        ),
      );

      controller.add({});
      await tester.pumpAndSettle();

      expect(find.text('لا تتوفر وسيلة دفع حاليًا'), findsOneWidget);
      final button = tester.widget<FilledButton>(
        find.ancestor(
          of: find.text('إرسال طلب الدفع'),
          matching: find.byType(FilledButton),
        ),
      );
      expect(button.onPressed, isNull);
    },
  );
}
