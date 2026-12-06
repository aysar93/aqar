import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:aqar/bookings/booking_screen.dart';
import 'package:aqar/bookings/booking_media_local_hooks.dart';
import 'package:aqar/bookings/booking_media_service.dart';
import 'package:aqar/bookings/admin/tabs/booking_admin_media_reviews_tab.dart';

// Minimal valid 1x1 PNG bytes for Image.memory preview in widget tests.
final Uint8List _kValidPngBytes = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
]);

class _FakeMediaHooks extends BookingMediaLocalHooks {
  @override
  void checkLocalOnly() {}

  @override
  Stream<T> document<T>(Stream<T> source) => source;

  @override
  Stream<T> query<T>(Stream<T> source) => source;

  @override
  Future<Uint8List?> pick(bool video) async => video
      ? Uint8List.fromList([0, 0, 0, 24, 102, 116, 121, 112, 109, 112, 52, 50])
      : _kValidPngBytes;
}

Widget _wrapRtl(Widget child) => MaterialApp(
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(body: child),
      ),
    );

void main() {
  group('Property/Venue Media Approval Workflow Tests', () {
    testWidgets(
      'New venue owner can queue photo & video BEFORE saving/approval, preview, set main, and remove',
      (tester) async {
        tester.view.physicalSize = const Size(900, 1800);
        tester.view.devicePixelRatio = 1.0;
        final prevHost = BookingMediaService.emulatorHost;
        BookingMediaService.emulatorHost = '127.0.0.1';
        addTearDown(() {
          BookingMediaService.emulatorHost = prevHost;
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: BookingVenueEditor(
                ownerMode: true,
                data: const {'ownerId': 'owner_1'},
                localMediaHooks: _FakeMediaHooks(),
                call: (name, data) async => {'id': 'v_new_123'},
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.ensureVisible(find.text('الوسائط والشروط'));
        await tester.tap(find.text('الوسائط والشروط'));
        await tester.pumpAndSettle();

        // Owner sees pre-save photo & video buttons immediately on new venue
        expect(find.text('إضافة صور قبل الحفظ (10 MB)'), findsOneWidget);
        expect(find.text('إضافة فيديو قبل الحفظ (50 MB)'), findsOneWidget);

        // Queue a photo and a video BEFORE saving
        await tester.tap(find.text('إضافة صور قبل الحفظ (10 MB)'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('إضافة فيديو قبل الحفظ (50 MB)'));
        await tester.pumpAndSettle();

        expect(find.text('صورة #1 (الصورة الرئيسية)'), findsOneWidget);
        expect(find.text('فيديو #2'), findsOneWidget);

        // Owner can remove queued item before sending
        final deleteBtns = find.byTooltip('حذف قبل الإرسال');
        expect(deleteBtns, findsNWidgets(2));
        await tester.tap(deleteBtns.last);
        await tester.pumpAndSettle();
        expect(find.text('فيديو #2'), findsNothing);
        expect(find.text('صورة #1 (الصورة الرئيسية)'), findsOneWidget);
      },
    );

    testWidgets(
      'Admin Media Reviews Tab displays pending & legacy statuses, approves v3 & legacy v1, rejects with reason, and shows history',
      (tester) async {
        tester.view.physicalSize = const Size(900, 1800);
        tester.view.devicePixelRatio = 1.0;
        final prevHost = BookingMediaService.emulatorHost;
        BookingMediaService.emulatorHost = '127.0.0.1';
        addTearDown(() {
          BookingMediaService.emulatorHost = prevHost;
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final calls = <Map<String, dynamic>>[];
        final testReviews = <Map<String, dynamic>>[
          {
            '_id': 'media_v3_1',
            'venueId': 'venue_1',
            'ownerUid': 'owner_1',
            'path': 'booking_media_v3/venue_1/owner_1/img1.jpg',
            'type': 'image/jpeg',
            'schemaVersion': 3,
            'status': 'pending',
            'createdAt': '2026-12-05 10:00',
          },
          {
            '_id': 'media_legacy_1',
            'venueId': 'venue_2',
            'ownerId': 'owner_2',
            'path': 'booking_media/venue_2/owner_2/vid1.mp4',
            'type': 'video/mp4',
            'status': 'مراجعة الادارة',
            'createdAt': '2026-12-04 09:30',
          },
          {
            '_id': 'media_hist_1',
            'venueId': 'venue_1',
            'ownerUid': 'owner_1',
            'path': 'booking_media_v3/venue_1/owner_1/old.jpg',
            'type': 'image/jpeg',
            'schemaVersion': 3,
            'status': 'delete_pending',
            'reviewDecision': 'rejected',
            'rejectionReason': 'الصورة غير واضحة',
            'createdAt': '2026-12-03 14:00',
          },
        ];

        final testVenues = <String, Map<String, dynamic>>{
          'venue_1': {'name': 'شاليه النخيل', 'ownerName': 'أحمد علي'},
          'venue_2': {'name': 'مزرعة الفرات', 'ownerName': 'سعد كريم'},
        };

        await tester.pumpWidget(
          _wrapRtl(
            BookingAdminMediaReviewsTab(
              testReviews: testReviews,
              testVenuesById: testVenues,
              callHook: (name, data) async {
                calls.add({'name': name, 'data': data});
                return {'ok': true};
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Both pending AND legacy 'مراجعة الادارة' appear in Pending tab (2)
        expect(find.text('بانتظار المراجعة (2)'), findsOneWidget);
        expect(find.text('سجل المراجعات (1)'), findsOneWidget);
        expect(find.text('شاليه النخيل'), findsOneWidget);
        expect(find.text('مزرعة الفرات'), findsOneWidget);
        expect(find.text('المالك: أحمد علي'), findsOneWidget);

        // Approve v3 media
        final approveBtns = find.text('موافقة على التعديلات');
        expect(approveBtns, findsNWidgets(2));
        await tester.tap(approveBtns.first);
        await tester.pumpAndSettle();
        expect(calls.length, 1);
        expect(calls[0]['name'], 'reviewBookingExternalMedia');
        expect(calls[0]['data']['mediaId'], 'media_v3_1');
        expect(calls[0]['data']['approved'], true);

        // Reject legacy v1 media with reason
        final rejectBtns = find.text('رفض التعديلات');
        await tester.tap(rejectBtns.last);
        await tester.pumpAndSettle();
        expect(find.text('رفض تعديل الوسائط'), findsOneWidget);
        await tester.enterText(find.byType(TextField), 'جودة الفيديو منخفضة');
        await tester.tap(find.text('تأكيد الرفض'));
        await tester.pumpAndSettle();

        expect(calls.length, 2);
        expect(calls[1]['name'], 'reviewBookingMedia');
        expect(calls[1]['data']['mediaId'], 'media_legacy_1');
        expect(calls[1]['data']['approved'], false);
        expect(calls[1]['data']['reason'], 'جودة الفيديو منخفضة');

        // Switch to History tab and verify rejection reason is visible
        await tester.tap(find.text('سجل المراجعات (1)'));
        await tester.pumpAndSettle();
        expect(find.text('مرفوض'), findsOneWidget);
        expect(find.text('سبب الرفض: الصورة غير واضحة'), findsOneWidget);
      },
    );
  });
}
