import 'package:aqar/bookings/booking_browse_ui.dart';
import 'package:aqar/bookings/booking_screen.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:aqar/bookings/admin/booking_reel_media_service.dart';
import 'package:aqar/utils/property_default_images.dart';

void main() {
  group('Issue 1: BookingBrowseContent removes refresh button above featured',
      () {
    testWidgets('does not show تحديث button above المميزة even with onRefresh',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: SingleChildScrollView(
                child: BookingBrowseContent(
                  venues: const [],
                  featuredVenues: const [],
                  hasMore: true,
                  onOpen: (_) {},
                  onLoadMore: () {},
                  onRefresh: () {},
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('المميزة'), findsOneWidget);
      expect(find.text('استكشف الأماكن'), findsOneWidget);
      expect(find.text('عرض المزيد'), findsOneWidget);
      expect(find.text('تحديث'), findsNothing);
      expect(find.byIcon(Icons.refresh_rounded), findsNothing);
    });
  });

  group('Issue 3: BookingReelMediaService friendlyUploadError', () {
    test('maps object-not-found, unauthorized, and network errors clearly', () {
      expect(
        BookingReelMediaService.friendlyUploadError(
          FirebaseException(
              plugin: 'firebase_storage', code: 'object-not-found'),
        ),
        contains('object-not-found'),
      );
      expect(
        BookingReelMediaService.friendlyUploadError(
          FirebaseException(plugin: 'firebase_storage', code: 'unauthorized'),
        ),
        contains('صلاحية'),
      );
      expect(
        BookingReelMediaService.friendlyUploadError(
          FirebaseException(
              plugin: 'firebase_storage', code: 'network-request-failed'),
        ),
        contains('الإنترنت'),
      );
    });
  });

  group('Issue 4: bookingRun and BookingVenueEditor create + retry flow', () {
    testWidgets('bookingRun shows StateError message instead of generic text',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => bookingRun(context, () async {
                  throw StateError('رسالة تحقق واضحة');
                }),
                child: const Text('run'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('run'));
      await tester.pump();
      expect(find.text('رسالة تحقق واضحة'), findsOneWidget);
    });

    testWidgets(
        'BookingVenueEditor binds returned venueId after create and prevents duplicates on retry',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final calls = <Map<String, dynamic>>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: BookingVenueEditor(
              ownerMode: true,
              data: const {'ownerId': 'owner-1'},
              call: (name, data) async {
                calls.add({'name': name, ...data});
                return {'id': 'created-venue-99'};
              },
            ),
          ),
        ),
      );

      expect(
        find.text(
            'احفظ المكان أولًا لتتمكن من رفع الصور والفيديو وإثبات الملكية.'),
        findsNothing,
      );

      Future<void> fill(String label, String value) async {
        final f = find.byWidgetPredicate(
          (w) =>
              w is TextField &&
              (w.decoration?.labelText?.contains(label) ?? false),
        );
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.enterText(f, value);
      }

      // Fill required fields across tabs
      await fill('اسم المكان', 'شاليه النخيل');
      await tester.tap(find.text('الأسعار والفترات'));
      await tester.pumpAndSettle();
      await fill('السعر الثابت لكل حجز بالدينار', '150000');
      await fill('الإلغاء المجاني قبل الدخول', '24');
      await fill('استرداد العربون بعد المهلة', '50');

      await tester.tap(find.text('الموقع الجغرافي'));
      await tester.pumpAndSettle();
      await fill('الموقع', 'الرمادي - الأنبار');

      await tester.ensureVisible(find.text('الوسائط والشروط'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('الوسائط والشروط'));
      await tester.pumpAndSettle();
      expect(
        find.text(
            'احفظ المكان أولًا لتتمكن من رفع الصور والفيديو وإثبات الملكية.'),
        findsOneWidget,
      );
      final termsFinder = find.byWidgetPredicate(
        (w) =>
            w is TextField &&
            (w.decoration?.labelText?.contains('شروط المكان') ?? false),
      );
      final verticalScrollable = find.byWidgetPredicate(
        (w) => w is Scrollable && w.axis == Axis.vertical,
      );
      await tester.scrollUntilVisible(
        termsFinder,
        200,
        scrollable: verticalScrollable.first,
      );
      await tester.pumpAndSettle();
      await fill('شروط المكان', 'يرجى الالتزام بالهدوء');

      // First save -> creates venue with id == null
      await tester.tap(find.text('حفظ بيانات المكان'));
      await tester.pumpAndSettle();

      expect(calls.length, 1);
      expect(calls[0]['id'], isNull);
      expect(calls[0]['ownerId'], 'owner-1');
      expect(
        find.text('تم إنشاء المكان بنجاح! يمكنك الآن رفع الصور والفيديو.'),
        findsOneWidget,
      );
      // Media upload buttons are now unlocked for the newly created venue
      expect(find.text('رفع صورة للمراجعة (10 MB)'), findsOneWidget);
      expect(find.text('رفع فيديو للمراجعة (50 MB)'), findsOneWidget);

      // Second save -> updates existing venueId instead of creating duplicate
      await tester.tap(find.text('حفظ بيانات المكان'));
      await tester.pumpAndSettle();

      expect(calls.length, 2);
      expect(calls[1]['id'], 'created-venue-99');
    });
  });

  group('Production Bug Fixes (1.0.6+23 follow-up)', () {
    test('BookingReelMediaService.effectiveBucketFor resolves active bucket',
        () {
      expect(
        BookingReelMediaService.effectiveBucketFor(
          'aqar-9f3f9',
          'aqar-9f3f9.firebasestorage.app',
        ),
        'aqar-9f3f9-media-canary',
      );
      expect(
        BookingReelMediaService.effectiveBucketFor(
          'demo-aqar',
          'demo-aqar.appspot.com',
        ),
        'demo-aqar.appspot.com',
      );
    });

    testWidgets(
        'BookingVenueEditor ownerMode with shifts sends non-null deposit and validates shift price >= deposit',
        (tester) async {
      final calls = <Map<String, dynamic>>[];

      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: BookingVenueEditor(
              ownerMode: true,
              data: const {'ownerId': 'owner-1', 'pricingMode': 'shifts'},
              call: (name, payload) async {
                calls.add(Map<String, dynamic>.from(payload));
                return {'id': 'venue-shifts-1'};
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> fill(String label, String value) async {
        final field = find.byWidgetPredicate(
          (w) =>
              w is TextField &&
              (w.decoration?.labelText?.contains(label) ?? false),
        );
        if (field.evaluate().isEmpty) {
          final verticalScroll = find.byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          );
          await tester.scrollUntilVisible(
            field,
            200,
            scrollable: verticalScroll.first,
          );
        }
        await tester.ensureVisible(field.first);
        await tester.pumpAndSettle();
        await tester.enterText(field.first, value);
        await tester.pumpAndSettle();
      }

      await fill('اسم المكان', 'شاليه النخيل');
      await tester.tap(find.text('الأسعار والفترات'));
      await tester.pumpAndSettle();
      await fill('الإلغاء المجاني قبل الدخول', '24');
      await fill('استرداد العربون بعد المهلة', '50');

      await tester.tap(find.text('الموقع الجغرافي'));
      await tester.pumpAndSettle();
      await fill('الموقع', 'الرمادي');

      await tester.ensureVisible(find.text('الوسائط والشروط'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('الوسائط والشروط'));
      await tester.pumpAndSettle();
      await fill('شروط المكان', 'يرجى الالتزام بالشروط');

      await tester.tap(find.text('حفظ بيانات المكان'));
      await tester.pumpAndSettle();

      expect(calls.length, 1);
      expect(calls[0]['deposit'], 50000);
      expect(calls[0]['pricingMode'], 'shifts');
      expect((calls[0]['shifts'] as List).length, 2);
    });

    testWidgets(
        'BookingVenueEditor rejects shift price below deposit with clear Arabic error',
        (tester) async {
      final calls = <Map<String, dynamic>>[];

      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: BookingVenueEditor(
              ownerMode: true,
              data: const {
                'ownerId': 'owner-1',
                'pricingMode': 'shifts',
                'deposit': 100000,
              },
              call: (name, payload) async {
                calls.add(Map<String, dynamic>.from(payload));
                return {'id': 'should-not-save'};
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> fill(String label, String value) async {
        final field = find.byWidgetPredicate(
          (w) =>
              w is TextField &&
              (w.decoration?.labelText?.contains(label) ?? false),
        );
        if (field.evaluate().isEmpty) {
          final verticalScroll = find.byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          );
          await tester.scrollUntilVisible(
            field,
            200,
            scrollable: verticalScroll.first,
          );
        }
        await tester.ensureVisible(field.first);
        await tester.pumpAndSettle();
        await tester.enterText(field.first, value);
        await tester.pumpAndSettle();
      }

      await fill('اسم المكان', 'قاعة الأندلس');

      await tester.tap(find.text('الأسعار والفترات'));
      await tester.pumpAndSettle();
      // Default morning price is 100000; lower it below deposit (100000) -> 40000
      await fill('سعر الفترة (د.ع)', '40000');
      await fill('الإلغاء المجاني قبل الدخول', '24');
      await fill('استرداد العربون بعد المهلة', '50');

      await tester.tap(find.text('الموقع الجغرافي'));
      await tester.pumpAndSettle();
      await fill('الموقع', 'الرمادي');

      await tester.ensureVisible(find.text('الوسائط والشروط'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('الوسائط والشروط'));
      await tester.pumpAndSettle();
      await fill('شروط المكان', 'يرجى الالتزام بالشروط');

      await tester.tap(find.text('حفظ بيانات المكان'));
      await tester.pumpAndSettle();

      expect(calls, isEmpty);
      expect(
        find.text(
            'سعر الفترة الصباحية (40000 د.ع) يجب ألا يقل عن قيمة العربون (100000 د.ع)'),
        findsOneWidget,
      );
    });

    test(
        'PropertyDefaultImages.resolveDisplayImage keeps UI fallback separate from Firestore',
        () {
      expect(
        PropertyDefaultImages.resolveDisplayImage(
          images: const [],
          imageUrl: '',
          propertyType: 'شقة',
        ),
        'assets/images/defaults/apartment.png',
      );
      expect(
        PropertyDefaultImages.resolveDisplayImage(
          images: const ['https://cdn.example.com/p1.jpg'],
          imageUrl: '',
          propertyType: 'شقة',
        ),
        'https://cdn.example.com/p1.jpg',
      );
      expect(
        PropertyDefaultImages.resolveDisplayImage(
          images: const [],
          imageUrl: 'https://cdn.example.com/p2.jpg',
          propertyType: 'بيت',
        ),
        'https://cdn.example.com/p2.jpg',
      );
    });
  });
}
