import 'dart:typed_data';

import 'package:aqar/bookings/booking_media_local_hooks.dart';
import 'package:aqar/bookings/booking_media_service.dart';
import 'package:aqar/bookings/booking_screen.dart';
import 'package:aqar/bookings/booking_shift_visual.dart';
import 'package:aqar/bookings/booking_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/booking_intent_store_fake.dart';

class _FakeLocalMediaHooks extends BookingMediaLocalHooks {
  _FakeLocalMediaHooks({Uint8List? bytes})
      : _bytes = bytes ?? Uint8List.fromList([255, 216, 255, 224]);

  final Uint8List _bytes;

  @override
  void checkLocalOnly() {}

  @override
  Stream<T> document<T>(Stream<T> source) => const Stream.empty();

  @override
  Stream<T> query<T>(Stream<T> source) => const Stream.empty();

  @override
  Future<Uint8List?> pick(bool video) async => _bytes;
}

Widget _wrapRtl(Widget child, {ThemeData? theme}) {
  return MaterialApp(
    theme: theme ?? ThemeData.light(),
    locale: const Locale('ar'),
    supportedLocales: const [Locale('ar'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: Directionality(
      textDirection: TextDirection.rtl,
      child: child,
    ),
  );
}

void main() {
  group('Audit bugfix regressions', () {
    testWidgets('Venue editor TabBar uses readable non-white labelColor in Light Mode',
        (tester) async {
      await tester.pumpWidget(
        _wrapRtl(
          BookingVenueEditor(
            ownerMode: true,
            data: const {'ownerId': 'owner_1', 'name': 'شاليه النخيل'},
            call: (name, data) async => {'id': 'v1'},
          ),
          theme: ThemeData.light(),
        ),
      );
      await tester.pump();

      final tabBar = tester.widget<TabBar>(find.byType(TabBar));
      expect(tabBar.labelColor, isNot(Colors.white));
      expect(tabBar.unselectedLabelColor, isNot(Colors.white70));
      expect(find.text('البيانات الأساسية'), findsOneWidget);
      expect(find.text('الأسعار والفترات'), findsOneWidget);
      expect(find.text('الوسائط والشروط'), findsOneWidget);
    });

    testWidgets('Venue editor loads and saves bathrooms, pools, parkingSpots, area',
        (tester) async {
      Map<String, dynamic>? savedPayload;
      await tester.pumpWidget(
        _wrapRtl(
          BookingVenueEditor(
            venueId: 'venue_1',
            ownerMode: true,
            data: const {
              'ownerId': 'owner_1',
              'name': 'مزرعة الفرات',
              'location': 'الرمادي',
              'capacity': 25,
              'bedrooms': 3,
              'bathrooms': 4,
              'pools': 2,
              'parkingSpots': 6,
              'area': 1200,
              'price': 250000,
              'deposit': 50000,
              'terms': 'الالتزام بالهدوء',
              'cancellationPolicy': {
                'freeCancellationHours': 24,
                'lateRefundPercent': 50,
              },
              'latitude': 33.42,
              'longitude': 43.30,
            },
            call: (name, data) async {
              if (name == 'saveBookingVenue') {
                savedPayload = Map<String, dynamic>.from(data);
                return {'id': 'venue_1'};
              }
              return {};
            },
          ),
        ),
      );
      await tester.pump();

      await tester.drag(find.byType(ListView).first, const Offset(0, -350));
      await tester.pump();

      expect(find.widgetWithText(TextField, '4'), findsOneWidget);
      expect(find.widgetWithText(TextField, '2'), findsOneWidget);
      expect(find.widgetWithText(TextField, '6'), findsOneWidget);
      expect(find.widgetWithText(TextField, '1200'), findsOneWidget);

      await tester.tap(find.text('حفظ بيانات المكان'));
      await tester.pumpAndSettle();

      expect(savedPayload, isNotNull);
      expect(savedPayload!['bathrooms'], 4);
      expect(savedPayload!['pools'], 2);
      expect(savedPayload!['parkingSpots'], 6);
      expect(savedPayload!['area'], 1200);
    });

    testWidgets('Venue editor media tab guides new venue and uploads for saved venue',
        (tester) async {
      await tester.pumpWidget(
        _wrapRtl(
          BookingVenueEditor(
            ownerMode: true,
            data: const {'ownerId': 'owner_1'},
            call: (name, data) async => {'id': 'v_new'},
          ),
        ),
      );
      await tester.pump();
      await tester.ensureVisible(find.text('الوسائط والشروط'));
      await tester.tap(find.text('الوسائط والشروط'));
      await tester.pumpAndSettle();
      expect(
        find.text('احفظ بيانات المكان أولاً لتتمكن من رفع الصور والفيديو.'),
        findsOneWidget,
      );

      final calls = <String>[];
      await tester.pumpWidget(
        _wrapRtl(
          BookingVenueEditor(
            key: const ValueKey('saved_venue_editor'),
            venueId: 'venue_saved',
            ownerMode: true,
            data: const {'ownerId': 'owner_1'},
            localMediaHooks: _FakeLocalMediaHooks(),
            call: (name, data) async {
              calls.add(name);
              return {'mediaId': 'm1', 'path': 'booking_media_v3/venue_saved/owner_1/m1.jpg'};
            },
          ),
        ),
      );
      await tester.pump();
      await tester.ensureVisible(find.text('الوسائط والشروط'));
      await tester.tap(find.text('الوسائط والشروط'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).first, const Offset(0, -150));
      await tester.pump();
      await tester.tap(find.text('رفع صورة للمراجعة (10 MB)'));
      await tester.pumpAndSettle();

      expect(calls, contains('uploadBookingImage'));
      expect(find.text('اكتملت عملية الرفع'), findsOneWidget);
    });

    test('Shifts display distinguishes morning, evening, morning+evening, and fullDay', () {
      final morningOnly = bookingCardShifts({
        'pricingMode': 'shifts',
        'shifts': [
          {'id': 'shift_morning_1', 'name': 'الفترة الصباحية', 'checkInMinute': 480, 'checkOutMinute': 840, 'price': 100000},
        ],
      });
      expect(morningOnly, ['صباحي']);

      final eveningOnly = bookingCardShifts({
        'pricingMode': 'shifts',
        'shifts': [
          {'id': 'shift_evening_1', 'name': 'الفترة المسائية', 'checkInMinute': 900, 'checkOutMinute': 1380, 'price': 150000},
        ],
      });
      expect(eveningOnly, ['مسائي']);

      final bothShifts = bookingCardShifts({
        'pricingMode': 'shifts',
        'shifts': [
          {'id': 'shift_morning_1', 'name': 'الفترة الصباحية', 'checkInMinute': 480, 'checkOutMinute': 840, 'price': 100000},
          {'id': 'shift_evening_1', 'name': 'الفترة المسائية', 'checkInMinute': 900, 'checkOutMinute': 1380, 'price': 150000},
        ],
      });
      expect(bothShifts, ['صباحي', 'مسائي']);
      expect(bothShifts, isNot(contains('يوم كامل')));

      final fullDayOnly = bookingCardShifts({
        'pricingMode': 'shifts',
        'shifts': [
          {'id': 'shift_fullday_1', 'name': 'يوم كامل', 'checkInMinute': 480, 'checkOutMinute': 1380, 'price': 250000},
        ],
      });
      expect(fullDayOnly, ['يوم كامل']);

      expect(
        BookingShiftVisual.classify(checkInMinute: 720, checkOutMinute: 1200),
        BookingShiftKind.evening,
      );
    });

    testWidgets('BookingPeriodBadge renders distinct icons for morning, evening, night, and fullDay',
        (tester) async {
      await tester.pumpWidget(
        _wrapRtl(
          const Scaffold(
            body: Row(
              children: [
                BookingPeriodBadge(shift: {'kind': 'morning', 'name': 'صباحي'}),
                BookingPeriodBadge(shift: {'kind': 'evening', 'name': 'مسائي'}),
                BookingPeriodBadge(shift: {'kind': 'night', 'name': 'ليلي'}),
                BookingPeriodBadge(shift: {'kind': 'full_day', 'name': 'يوم كامل'}),
              ],
            ),
          ),
        ),
      );

      expect(find.byIcon(Icons.wb_sunny_rounded), findsOneWidget);
      expect(find.byIcon(Icons.wb_twilight_rounded), findsOneWidget);
      expect(find.byIcon(Icons.nights_stay_rounded), findsOneWidget);
      expect(find.byIcon(Icons.timelapse_rounded), findsOneWidget);
    });

    test('prepareImageUploadBytes handles compressed JPEG, oversized fallback, HEIC/WEBP, and >10MB limits', () async {
      final validJpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3]);
      final heicBytes = Uint8List.fromList([0, 0, 0, 24, 0x66, 0x74, 0x79, 0x70, 0x68, 0x65, 0x69, 0x63]);
      final webpBytes = Uint8List.fromList([0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, 0x57, 0x45, 0x42, 0x50]);

      // 1. Compressed JPEG succeeds
      final compressedOk = await BookingMediaService.prepareImageUploadBytes(
        validJpeg,
        compress: (_) async => Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xDB, 9]),
      );
      expect(compressedOk, [0xFF, 0xD8, 0xFF, 0xDB, 9]);

      // 2. Large JPEG (7 MB) where compression fails is rejected cleanly
      final sevenMbJpeg = Uint8List(7 * 1024 * 1024)
        ..[0] = 0xFF
        ..[1] = 0xD8
        ..[2] = 0xFF;
      await expectLater(
        () => BookingMediaService.prepareImageUploadBytes(
          sevenMbJpeg,
          compress: (_) async => throw StateError('compress failed'),
        ),
        throwsA(isA<StateError>()),
      );

      // 3a. HEIC/WEBP that compresses to JPEG succeeds
      final heicConverted = await BookingMediaService.prepareImageUploadBytes(
        heicBytes,
        compress: (_) async => validJpeg,
      );
      expect(heicConverted, validJpeg);

      // 3b. HEIC/WEBP where compression fails is rejected cleanly
      await expectLater(
        () => BookingMediaService.prepareImageUploadBytes(
          webpBytes,
          compress: (_) async => throw StateError('compress failed'),
        ),
        throwsA(isA<StateError>()),
      );

      // 4. Image > 10 MB is rejected immediately
      final elevenMb = Uint8List(11 * 1024 * 1024);
      await expectLater(
        () => BookingMediaService.prepareImageUploadBytes(elevenMb),
        throwsA(isA<StateError>()),
      );
    });

    testWidgets('Venue editor shows error and does not claim success when server upload fails',
        (tester) async {
      final calls = <String>[];
      await tester.pumpWidget(
        _wrapRtl(
          BookingVenueEditor(
            key: const ValueKey('failed_upload_editor'),
            venueId: 'venue_err',
            ownerMode: true,
            data: const {
              'ownerId': 'owner_1',
              'mediaPaths': ['booking_media_v3/venue_err/owner_1/keep.jpg'],
            },
            localMediaHooks: _FakeLocalMediaHooks(),
            call: (name, data) async {
              calls.add(name);
              throw StateError('تم رفض الاتصال بالخادم');
            },
          ),
        ),
      );
      await tester.pump();
      await tester.ensureVisible(find.text('الوسائط والشروط'));
      await tester.tap(find.text('الوسائط والشروط'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).first, const Offset(0, -150));
      await tester.pump();
      await tester.tap(find.text('رفع صورة للمراجعة (10 MB)'));
      await tester.pumpAndSettle();

      expect(find.text('تعذر رفع الملف'), findsOneWidget);
      expect(find.text('اكتملت عملية الرفع'), findsNothing);
      expect(calls, ['uploadBookingImage']);
    });

    testWidgets('Venue editor full round-trip: load, edit, save, reopen shows updated metadata',
        (tester) async {
      final serverStore = <String, dynamic>{
        'ownerId': 'owner_1',
        'name': 'شاليه النخيل',
        'location': 'الرمادي',
        'capacity': 20,
        'bedrooms': 3,
        'bathrooms': 2,
        'pools': 1,
        'parkingSpots': 3,
        'area': 500,
        'price': 250000,
        'deposit': 50000,
        'terms': 'الالتزام بالهدوء',
        'cancellationPolicy': {
          'freeCancellationHours': 24,
          'lateRefundPercent': 50,
        },
        'latitude': 33.42,
        'longitude': 43.30,
      };

      Future<Map<String, dynamic>> mockCall(
          String name, Map<String, dynamic> data) async {
        if (name == 'saveBookingVenue') {
          serverStore
            ..['bathrooms'] = data['bathrooms']
            ..['pools'] = data['pools']
            ..['parkingSpots'] = data['parkingSpots']
            ..['area'] = data['area'];
          return {'id': 'venue_rt'};
        }
        return {};
      }

      await tester.pumpWidget(
        _wrapRtl(
          BookingVenueEditor(
            key: const ValueKey('rt_open_1'),
            venueId: 'venue_rt',
            ownerMode: true,
            data: Map<String, dynamic>.from(serverStore),
            onSaved: () {},
            call: mockCall,
          ),
        ),
      );
      await tester.pump();
      await tester.drag(find.byType(ListView).first, const Offset(0, -350));
      await tester.pump();

      await tester.enterText(find.widgetWithText(TextField, '2'), '5');
      await tester.enterText(find.widgetWithText(TextField, '1'), '2');
      await tester.enterText(find.widgetWithText(TextField, '3').last, '8');
      await tester.enterText(find.widgetWithText(TextField, '500'), '1450');

      await tester.tap(find.text('حفظ بيانات المكان'));
      await tester.pumpAndSettle();

      await tester.pumpWidget(
        _wrapRtl(
          BookingVenueEditor(
            key: const ValueKey('rt_open_2'),
            venueId: 'venue_rt',
            ownerMode: true,
            data: Map<String, dynamic>.from(serverStore),
            onSaved: () {},
            call: mockCall,
          ),
        ),
      );
      await tester.pump();
      await tester.drag(find.byType(ListView).first, const Offset(0, -350));
      await tester.pump();

      expect(find.widgetWithText(TextField, '5'), findsOneWidget);
      expect(find.widgetWithText(TextField, '2'), findsOneWidget);
      expect(find.widgetWithText(TextField, '8'), findsOneWidget);
      expect(find.widgetWithText(TextField, '1450'), findsOneWidget);
    });

    testWidgets('BookingRequestScreen enforces G48 dynamic category deposit and fail-closed policy (no 50000 fallback)',
        (tester) async {
      // 1. Valid category policy resolves to the admin-approved deposit (75,000).
      await tester.pumpWidget(
        _wrapRtl(
          BookingRequestScreen(
            key: const ValueKey('g48_valid_cat_75k'),
            venueId: 'farm_legacy',
            venue: const {
              'name': 'مزرعة قديمة',
              'location': 'الفلوجة',
              'category': 'farm',
              'pricingMode': 'fixed',
              'price': 300000,
              'terms': 'شروط',
              'active': true,
            },
            intentStore: MemoryIntentStore(),
            currentUserId: () => 'cust_1',
            resolveCategoryDeposit: (cat) async => cat == 'farm' ? 75000 : null,
            call: (name, data) async => {'slots': []},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('75,000'), findsWidgets);
      expect(find.textContaining('50,000'), findsNothing);

      // 2. Missing category policy fails closed (0) and never falls back to legacy 50,000.
      await tester.pumpWidget(
        _wrapRtl(
          BookingRequestScreen(
            key: const ValueKey('g48_missing_policy_fail_closed'),
            venueId: 'other_legacy',
            venue: const {
              'name': 'مكان قديم',
              'location': 'هيت',
              'category': 'other',
              'pricingMode': 'fixed',
              'price': 180000,
              'terms': 'شروط',
              'active': true,
            },
            intentStore: MemoryIntentStore(),
            currentUserId: () => 'cust_1',
            resolveCategoryDeposit: (_) async => null,
            call: (name, data) async => {'slots': []},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('50,000'), findsNothing);
      expect(find.textContaining('العربون 0'), findsWidgets);

      // 3. Invalid / non-positive category policy (0 or negative) never adopts a fallback deposit.
      await tester.pumpWidget(
        _wrapRtl(
          BookingRequestScreen(
            key: const ValueKey('g48_invalid_policy_fail_closed'),
            venueId: 'invalid_policy_venue',
            venue: const {
              'name': 'مكان بسياسة غير صالحة',
              'location': 'الرمادي',
              'category': 'chalet',
              'pricingMode': 'fixed',
              'price': 200000,
              'terms': 'شروط',
              'active': true,
            },
            intentStore: MemoryIntentStore(),
            currentUserId: () => 'cust_1',
            resolveCategoryDeposit: (_) async => -10000,
            call: (name, data) async => {'slots': []},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('50,000'), findsNothing);
      expect(find.textContaining('-10,000'), findsNothing);
      expect(find.textContaining('العربون 0'), findsWidgets);

      // 4. Non-override venue deposit cannot bypass admin category policy (75,000 wins over spoofed 10,000).
      await tester.pumpWidget(
        _wrapRtl(
          BookingRequestScreen(
            key: const ValueKey('g48_admin_policy_overrides_spoofed'),
            venueId: 'spoofed_venue',
            venue: const {
              'name': 'مزرعة مقيّدة بالسياسة',
              'location': 'الرمادي',
              'category': 'farm',
              'pricingMode': 'fixed',
              'price': 300000,
              'deposit': 10000,
              'depositOverride': false,
              'terms': 'شروط',
              'active': true,
            },
            intentStore: MemoryIntentStore(),
            currentUserId: () => 'cust_1',
            resolveCategoryDeposit: (cat) async => cat == 'farm' ? 75000 : null,
            call: (name, data) async => {'slots': []},
          ),
        ),
      );
      await tester.pumpAndSettle();
      // BookingRequestScreen's effective deposit bar resolves to the admin category policy (75,000),
      // never to the non-override spoofed venue deposit (10,000) or legacy 50,000.
      expect(find.textContaining('العربون 75,000'), findsWidgets);
      expect(find.textContaining('العربون 10,000'), findsNothing);
      expect(find.textContaining('50,000'), findsNothing);
    });
  });
}
