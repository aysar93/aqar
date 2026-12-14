import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:aqar/bookings/admin/tabs/booking_admin_bookings_tab.dart';
import 'package:aqar/bookings/booking_error_messages.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final Uint8List _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

const _approveLabel = 'اعتماد العربون وتأكيد الحجز';
const _rejectLabel = 'رفض الإيصال المالي';
const _partyNotice = 'يتطلب اعتماد أو رفض العربون مراجعاً مالياً مستقلاً عن طرفي الحجز.';

Map<String, dynamic> _booking() => <String, dynamic>{
      'status': 'payment_review',
      'venueName': 'شاليه الرافدين الملكي',
      'customerName': 'أحمد محمود الدليمي',
      'customerPhone': '07801234567',
      'ownerName': 'أبو محمد الدليمي',
      'ownerId': 'owner_1',
      'customerId': 'customer_1',
      'total': 200000,
      'deposit': 50000,
      'remaining': 150000,
      'paymentMethod': 'qicard',
      'transactionNumber': 'TX-998877',
      'receiptPath': 'booking_receipts/b101/customer_1/receipt.png',
      'version': 3,
    };

Widget _sheet({
  required String uid,
  bool isAdminOrFinance = true,
  Future<dynamic> Function(String, Map<String, dynamic>)? callHook,
}) =>
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          body: BookingAdminDetailsSheet(
            bookingId: 'b101',
            initialData: _booking(),
            bookingDocStream: const Stream.empty(),
            auditStream: const Stream.empty(),
            currentUid: uid,
            isAdminOrFinance: isAdminOrFinance,
            receiptLoader: (_) async => _png,
            callHook: callHook,
          ),
        ),
      ),
    );

Future<void> _configureTestViewport(WidgetTester tester) async {
  // Keep Flutter test's default 800px width (Ahem test font is wider than Cairo)
  // while providing vertical height so the details sheet ListView scrolls cleanly.
  tester.view.physicalSize = const Size(800, 1200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Future<void> _scrollToTarget(WidgetTester tester, Finder target) async {
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(
    target,
    250,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('bookingActionErrorMessage', () {
    test('maps backend reasons to clean Arabic guidance without technical prefixes', () {
      for (final reason in [
        'admin_or_finance_required',
        'reviewer_is_owner',
        'reviewer_is_customer',
        'reviewer_is_venue_staff',
        'already_reviewed',
        'not_awaiting_payment_review',
      ]) {
        final msg = bookingActionErrorMessage(FirebaseFunctionsException(
          code: 'failed-precondition',
          message: 'backend text',
          details: {'reason': reason},
        ));
        expect(msg, isNotEmpty, reason: reason);
        expect(msg, isNot(contains('firebase_functions')));
        expect(msg, isNot(contains('[')));
      }
    });

    test('falls back to server message, then generic Arabic message', () {
      expect(
        bookingActionErrorMessage(
            FirebaseFunctionsException(code: 'failed-precondition', message: 'الموعد محجوز')),
        'الموعد محجوز',
      );
      expect(bookingActionErrorMessage(Exception('boom')), 'تعذر تنفيذ العملية، حاول مرة أخرى');
      expect(bookingActionErrorMessage(TimeoutException('t')), contains('انتهت مهلة الاتصال'));
    });
  });

  group('Admin deposit approval UI', () {
    testWidgets('admin sees approve and reject buttons directly without finance reviewer gating',
        (tester) async {
      await _configureTestViewport(tester);
      final calls = <Map<String, dynamic>>[];
      await tester.pumpWidget(_sheet(
        uid: 'admin_1',
        callHook: (name, data) async {
          calls.add({'name': name, 'data': data});
          return {'ok': true};
        },
      ));
      await _scrollToTarget(tester, find.text(_approveLabel));
      expect(find.text(_approveLabel), findsOneWidget);
      expect(find.text(_rejectLabel), findsOneWidget);

      await tester.tap(find.text(_approveLabel));
      await tester.pumpAndSettle();
      await tester.tap(find.text('نعم، اعتمد الحجز'));
      await tester.pumpAndSettle();

      expect(calls, hasLength(1));
      expect(calls.single['name'], 'actOnBooking');
      expect(calls.single['data']['action'], 'confirmPayment');
      expect(calls.single['data']['version'], 3);
      expect(find.text('تم تنفيذ الإجراء بنجاح'), findsOneWidget);
    });

    testWidgets('booking owner cannot self-approve own booking', (tester) async {
      await _configureTestViewport(tester);
      await tester.pumpWidget(_sheet(uid: 'owner_1'));
      await _scrollToTarget(tester, find.text(_partyNotice));
      expect(find.text(_partyNotice), findsOneWidget);
      expect(find.text(_approveLabel), findsNothing);
    });

    testWidgets('customer cannot self-approve own booking', (tester) async {
      await _configureTestViewport(tester);
      await tester.pumpWidget(_sheet(uid: 'customer_1'));
      await _scrollToTarget(tester, find.text(_partyNotice));
      expect(find.text(_partyNotice), findsOneWidget);
      expect(find.text(_approveLabel), findsNothing);
    });

    testWidgets('backend rejection shows a friendly Arabic message without stack traces', (tester) async {
      await _configureTestViewport(tester);
      await tester.pumpWidget(_sheet(
        uid: 'admin_1',
        callHook: (name, data) async => throw FirebaseFunctionsException(
          code: 'failed-precondition',
          message: 'تمت مراجعة عربون هذا الحجز مسبقاً',
          details: const {'reason': 'already_reviewed'},
        ),
      ));
      await _scrollToTarget(tester, find.text(_approveLabel));
      await tester.tap(find.text(_approveLabel));
      await tester.pumpAndSettle();
      await tester.tap(find.text('نعم، اعتمد الحجز'));
      await tester.pumpAndSettle();

      expect(find.textContaining('firebase_functions'), findsNothing);
      expect(find.textContaining('فشل الإجراء'), findsNothing);
      expect(find.textContaining('تمت مراجعة عربون هذا الحجز مسبقاً'), findsOneWidget);
    });

    testWidgets('updates party check live when currentUid changes on same State (stranger -> owner -> admin)',
        (tester) async {
      await _configureTestViewport(tester);

      // 1. Mount with stranger_99 (unauthorized)
      await tester.pumpWidget(_sheet(uid: 'stranger_99', isAdminOrFinance: false));
      await tester.pumpAndSettle();
      expect(find.text(_approveLabel), findsNothing);

      // 2. Update same State to owner_1 (party to booking -> must block self-approval)
      await tester.pumpWidget(_sheet(uid: 'owner_1', isAdminOrFinance: true));
      await _scrollToTarget(tester, find.text(_partyNotice));
      expect(find.text(_partyNotice), findsOneWidget);
      expect(find.text(_approveLabel), findsNothing);
      expect(find.text(_rejectLabel), findsNothing);

      // 3. Update same State to independent admin_1 -> approve & reject buttons appear
      await tester.pumpWidget(_sheet(uid: 'admin_1', isAdminOrFinance: true));
      await _scrollToTarget(tester, find.text(_approveLabel));
      expect(find.text(_approveLabel), findsOneWidget);
      expect(find.text(_rejectLabel), findsOneWidget);
      expect(find.text(_partyNotice), findsNothing);
    });
  });
}
