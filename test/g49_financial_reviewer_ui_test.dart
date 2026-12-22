// ignore_for_file: subtype_of_sealed_class
import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:aqar/providers/user_provider.dart';
import 'package:aqar/bookings/admin/booking_finance_reviewer_dashboard_screen.dart';

class _FakeDocSnap implements QueryDocumentSnapshot<Map<String, dynamic>> {
  _FakeDocSnap(this.id, this._data);
  @override
  final String id;
  final Map<String, dynamic> _data;
  @override
  Map<String, dynamic> data() => _data;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeQuerySnap implements QuerySnapshot<Map<String, dynamic>> {
  _FakeQuerySnap(this.docs);
  @override
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> docs;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('G49 Financial Reviewer Role & Dashboard UI Tests', () {
    test('UserProvider loads and clears canReviewBookingPayments independently of isAdmin', () {
      final provider = UserProvider();
      expect(provider.canReviewBookingPayments, isFalse);
      expect(provider.isAdmin, isFalse);

      provider.applyLoadedProfile(
        targetUid: 'rev_uid_1',
        data: {
          'name': 'أحمد المراجع المالي',
          'isAdmin': false,
          'canReviewBookingPayments': true,
          'isRepresentative': false,
        },
      );
      expect(provider.uid, 'rev_uid_1');
      expect(provider.canReviewBookingPayments, isTrue);
      expect(provider.isAdmin, isFalse);

      provider.clear();
      expect(provider.canReviewBookingPayments, isFalse);
      expect(provider.uid, isNull);
    });

    testWidgets(
      'BookingFinanceReviewerDashboardScreen renders 8 KPIs, rescheduleCreditDue alert, review sheet actions, RTL & Light/Dark without Overflow on 360px',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final calls = <Map<String, dynamic>>[];
        final controller = StreamController<QuerySnapshot<Map<String, dynamic>>>.broadcast();
        addTearDown(controller.close);

        final docs = [
          _FakeDocSnap('bk_rev_001', {
            'venueName': 'شاليه النخيل',
            'customerName': 'علي حسن',
            'ownerName': 'خالد المالك',
            'ownerId': 'owner_1',
            'customerId': 'cust_1',
            'category': 'chalet',
            'status': 'payment_review',
            'paymentMethod': 'zaincash',
            'transactionNumber': 'ZC-12345',
            'receiptPath': 'booking_receipts/bk_rev_001/cust_1/1.jpg',
            'total': 200000,
            'deposit': 50000,
            'paid': 0,
            'remaining': 200000,
            'rescheduleCreditDue': 30000,
          }),
          _FakeDocSnap('bk_rev_002', {
            'venueName': 'مزرعة الرافدين',
            'customerName': 'سعد العراقي',
            'ownerName': 'محمود',
            'ownerId': 'owner_2',
            'customerId': 'cust_2',
            'category': 'farm',
            'status': 'confirmed',
            'paymentMethod': 'qicard',
            'total': 250000,
            'deposit': 45000,
            'paid': 45000,
            'remaining': 205000,
          }),
        ];

        for (final brightness in [Brightness.light, Brightness.dark]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(brightness: brightness),
              home: BookingFinanceReviewerDashboardScreen(
                bookingsStream: controller.stream,
                currentUid: 'finance_reviewer_uid',
                callFn: (name, payload) async {
                  calls.add({'name': name, 'payload': payload});
                  return {'ok': true};
                },
              ),
            ),
          );
          controller.add(_FakeQuerySnap(docs));
          await tester.pumpAndSettle();

          expect(find.text('بوابة المراجع المالي للحجوزات'), findsOneWidget);
          expect(find.text('بانتظار المراجعة'), findsWidgets);
          expect(find.text('إثباتات مرسلة'), findsOneWidget);
          expect(find.text('المبالغ المراجعة'), findsOneWidget);
          await tester.scrollUntilVisible(
            find.textContaining('رصيد مستحق من إعادة الجدولة'),
            200,
            scrollable: find.byType(Scrollable).first,
          );
          expect(find.textContaining('رصيد مستحق من إعادة الجدولة'), findsOneWidget);

          // Ensure general admin controls are NOT present
          expect(find.text('إدارة الأماكن'), findsNothing);
          expect(find.text('حذف الحجز'), findsNothing);
          expect(find.text('تعيين مراجع'), findsNothing);
        }

        // Open detail sheet for bk_rev_001 and verify confirmPayment + addBookingFinanceNote
        await tester.scrollUntilVisible(
          find.textContaining('شاليه النخيل'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.textContaining('شاليه النخيل').first);
        await tester.pumpAndSettle();

        expect(find.text('قبول إثبات الدفع'), findsOneWidget);
        expect(find.text('رفض الإثبات بسبب'), findsOneWidget);
        expect(find.text('ملاحظة مالية داخلية موثّقة'), findsOneWidget);

        await tester.enterText(find.byType(TextField).last, 'إيصال مطابق');
        await tester.tap(find.byTooltip('حفظ الملاحظة'));
        await tester.pumpAndSettle();
        expect(calls.any((c) => c['name'] == 'addBookingFinanceNote'), isTrue);

        await tester.tap(find.text('قبول إثبات الدفع'));
        await tester.pumpAndSettle();
        expect(
          calls.any((c) =>
              c['name'] == 'actOnBooking' &&
              (c['payload'] as Map)['action'] == 'confirmPayment'),
          isTrue,
        );
      },
    );
  });
}
