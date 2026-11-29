import 'package:aqar/bookings/admin/booking_reel_media_service.dart';
import 'package:aqar/bookings/admin/tabs/booking_admin_venues_tab.dart';
import 'package:aqar/bookings/booking_filters.dart';
import 'package:aqar/bookings/booking_media_service.dart';
import 'package:aqar/bookings/booking_storage_resolver.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Issue 1 & 3: Storage bucket and Reel upload error diagnostics', () {
    test('BookingStorageResolver resolves canary bucket for aqar-9f3f9', () {
      expect(
        BookingStorageResolver.effectiveBucketFor(
          'aqar-9f3f9',
          'aqar-9f3f9.firebasestorage.app',
        ),
        'aqar-9f3f9-media-canary',
      );
      expect(
        BookingStorageResolver.effectiveBucketFor(
          'aqar-staging',
          'aqar-staging.appspot.com',
        ),
        'aqar-staging.appspot.com',
      );
    });

    test('BookingMediaService.videoUrl strips -media-canary suffix when fallback', () {
      final url = BookingMediaService.videoUrl(
        'aqar-9f3f9-media-canary',
        'booking_media_v3/v1/u1/m1.mp4',
      );
      expect(
        url,
        'https://us-central1-aqar-9f3f9.cloudfunctions.net/bookingMediaContent?mediaId=m1',
      );
    });

    test('BookingReelMediaService.friendlyUploadError distinguishes Firestore admin vs Storage rules', () {
      final unauth = FirebaseException(
        plugin: 'firebase_storage',
        code: 'unauthorized',
      );
      expect(
        BookingReelMediaService.friendlyUploadError(unauth, verifiedAdmin: false),
        contains('ليست لديك صلاحية رفع فيديو ريلز الحجوزات'),
      );
      expect(
        BookingReelMediaService.friendlyUploadError(unauth, verifiedAdmin: true),
        contains('storage.rules'),
      );
    });
  });

  group('Issue 2: Unified booking amenities', () {
    test('bookingAmenities contains all 17 unified amenity keys', () {
      expect(bookingAmenities.length, 17);
      expect(bookingAmenities.containsKey('pool'), isTrue);
      expect(bookingAmenities.containsKey('gamingRoom'), isTrue);
      expect(bookingAmenities.containsKey('grill'), isTrue);
      expect(bookingAmenities.containsKey('accessible'), isTrue);
    });
  });

  group('Issue 4: Admin venue review, approve, publish, return, reject workflow', () {
    testWidgets('Admin can inspect pending venue and invoke approve, return, reject via Cloud Functions', (tester) async {
      final calls = <Map<String, dynamic>>[];

      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: BookingAdminVenuesTab(
                testVenues: const [
                  {
                    '_id': 'v_pending',
                    'name': 'شاليه النخيل التجريبي',
                    'location': 'الرمادي',
                    'category': 'chalet',
                    'ownerId': 'owner_1',
                    'ownerName': 'أحمد',
                    'price': 150000,
                    'deposit': 50000,
                    'capacity': 10,
                    'bedrooms': 2,
                    'amenities': ['pool', 'wifi', 'grill'],
                    'terms': 'الالتزام بالهدوء',
                    'verificationStatus': 'pending',
                    'active': false,
                  },
                ],
                callHook: (name, data) async {
                  calls.add({'name': name, 'data': data});
                  return {'ok': true};
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify filter chips including new 'مرفوضة' chip
      expect(find.text('مرفوضة'), findsOneWidget);
      expect(find.text('شاليه النخيل التجريبي'), findsOneWidget);

      // Open inspection sheet
      await tester.tap(find.text('شاليه النخيل التجريبي'));
      await tester.pumpAndSettle();

      // Verify amenities & capacity are displayed
      expect(find.textContaining('مسبح'), findsOneWidget);
      expect(find.textContaining('10 ضيف'), findsOneWidget);

      // Test "اعتماد المكان فقط (دون نشر)"
      final approveOnlyBtn = find.text('اعتماد المكان فقط (دون نشر)');
      await tester.ensureVisible(approveOnlyBtn);
      await tester.pumpAndSettle();
      await tester.tap(approveOnlyBtn);
      await tester.pumpAndSettle();
      expect(calls.last['name'], 'approveBookingVenue');
      expect(calls.last['data']['publish'], false);

      // Test "إعادة المكان إلى المالك لاستكمال البيانات"
      final returnBtn = find.text('إعادة المكان إلى المالك لاستكمال البيانات');
      await tester.ensureVisible(returnBtn);
      await tester.pumpAndSettle();
      await tester.tap(returnBtn);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'يرجى إضافة صور أوضح');
      await tester.tap(find.text('إرسال للمالك'));
      await tester.pumpAndSettle();
      expect(calls.last['name'], 'returnBookingVenueForRevision');
      expect(calls.last['data']['reason'], 'يرجى إضافة صور أوضح');

      // Test "رفض المكان نهائياً مع تسجيل السبب"
      final rejectBtn = find.text('رفض المكان نهائياً مع تسجيل السبب');
      await tester.ensureVisible(rejectBtn);
      await tester.pumpAndSettle();
      await tester.tap(rejectBtn);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'وثائق غير مطابقة');
      await tester.tap(find.text('تأكيد الرفض'));
      await tester.pumpAndSettle();
      expect(calls.last['name'], 'rejectBookingVenue');
      expect(calls.last['data']['reason'], 'وثائق غير مطابقة');
    });
  });
}
