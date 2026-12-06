import 'package:aqar/bookings/admin/booking_reel_editor_screen.dart';
import 'package:aqar/bookings/booking_reels_screen.dart';
import 'package:aqar/bookings/booking_screen.dart';
import 'package:aqar/bookings/booking_venue_details.dart';
import 'package:aqar/bookings/booking_widgets.dart';
import 'package:aqar/screens/admin/payment_account_settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/booking_intent_store_fake.dart';

Widget _rtlApp(Widget home, {ThemeData? theme}) {
  return MaterialApp(
    key: UniqueKey(),
    theme: theme ?? ThemeData.light(),
    locale: const Locale('ar'),
    supportedLocales: const [Locale('ar'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: Directionality(
      textDirection: TextDirection.rtl,
      child: home,
    ),
  );
}

void main() {
  group('Daily Shifts Classification, Distinct Icons & All 7 Combinations', () {
    test('microsecond shift IDs containing "24" NEVER misclassify as fullDay', () {
      // Exact production IDs that caused Morning+Evening to collapse into "يوم كامل".
      final prodMorning = {
        'id': 'shift_morning_1795817158244224',
        'name': 'الفترة الصباحية',
        'checkInMinute': 480,
        'checkOutMinute': 840,
        'price': 100000,
      };
      final prodEvening = {
        'id': 'shift_evening_1795817158244296',
        'name': 'الفترة المسائية',
        'checkInMinute': 900,
        'checkOutMinute': 1260,
        'price': 150000,
      };
      final prodNight = {
        'id': 'shift_night_1795817158244333',
        'name': 'الفترة الليلية',
        'checkInMinute': 1320,
        'checkOutMinute': 480,
        'price': 180000,
      };
      final prodFullDay = {
        'id': 'shift_fullday_1796332454847987',
        'name': 'يوم كامل',
        'checkInMinute': 480,
        'checkOutMinute': 1380,
        'price': 250000,
      };

      expect(BookingShiftVisual.resolve(prodMorning).kind,
          BookingShiftKind.morning);
      expect(BookingShiftVisual.resolve(prodEvening).kind,
          BookingShiftKind.evening);
      expect(
          BookingShiftVisual.resolve(prodNight).kind, BookingShiftKind.night);
      expect(BookingShiftVisual.resolve(prodFullDay).kind,
          BookingShiftKind.fullDay);

      // Morning + Evening ONLY (with '24' in IDs) must NOT display "يوم كامل"!
      final cardLabels = bookingCardShifts({
        'pricingMode': 'shifts',
        'shifts': [prodMorning, prodEvening],
      });
      expect(cardLabels, ['صباحي', 'مسائي']);
      expect(cardLabels, isNot(contains('يوم كامل')));
    });

    test('Morning, Evening, Night, and FullDay each have a visually distinct icon', () {
      final morning = BookingShiftVisual.specForKind(BookingShiftKind.morning);
      final evening = BookingShiftVisual.specForKind(BookingShiftKind.evening);
      final night = BookingShiftVisual.specForKind(BookingShiftKind.night);
      final fullDay = BookingShiftVisual.specForKind(BookingShiftKind.fullDay);

      final icons = {morning.icon, evening.icon, night.icon, fullDay.icon};
      expect(icons.length, 4);
      expect(morning.icon, Icons.wb_sunny_rounded);
      expect(evening.icon, Icons.wb_twilight_rounded);
      expect(night.icon, Icons.nights_stay_rounded);
      expect(fullDay.icon, Icons.timelapse_rounded);
    });

    test('All 7 required shift combinations map accurately to card labels', () {
      final m = {
        'id': 'shift_morning_1795817158244224',
        'kind': 'morning',
        'name': 'الفترة الصباحية',
        'checkInMinute': 480,
        'checkOutMinute': 840,
        'price': 100000,
      };
      final e = {
        'id': 'shift_evening_1795817158244296',
        'kind': 'evening',
        'name': 'الفترة المسائية',
        'checkInMinute': 900,
        'checkOutMinute': 1260,
        'price': 150000,
      };
      final n = {
        'id': 'shift_night_1795817158244333',
        'kind': 'night',
        'name': 'الفترة الليلية',
        'checkInMinute': 1320,
        'checkOutMinute': 480,
        'price': 170000,
      };
      final f = {
        'id': 'shift_fullday_1796332454847987',
        'kind': 'full_day',
        'name': 'يوم كامل',
        'checkInMinute': 480,
        'checkOutMinute': 1380,
        'price': 250000,
      };

      // 1. Morning only
      expect(bookingCardShifts({'pricingMode': 'shifts', 'shifts': [m]}),
          ['صباحي']);
      // 2. Evening only
      expect(bookingCardShifts({'pricingMode': 'shifts', 'shifts': [e]}),
          ['مسائي']);
      // 3. Night only
      expect(bookingCardShifts({'pricingMode': 'shifts', 'shifts': [n]}),
          ['ليلي']);
      // 4. Morning + Evening (no fullDay)
      expect(bookingCardShifts({'pricingMode': 'shifts', 'shifts': [m, e]}),
          ['صباحي', 'مسائي']);
      // 5. All shifts without fullDay
      expect(bookingCardShifts({'pricingMode': 'shifts', 'shifts': [m, e, n]}),
          ['صباحي', 'مسائي', 'ليلي']);
      // 6. FullDay only
      expect(bookingCardShifts({'pricingMode': 'shifts', 'shifts': [f]}),
          ['يوم كامل']);
      // 7. FullDay with all other shifts
      expect(
          bookingCardShifts({'pricingMode': 'shifts', 'shifts': [m, e, n, f]}),
          ['صباحي', 'مسائي', 'ليلي', 'يوم كامل']);
    });

    test('Overnight night shift calculates cross-midnight duration accurately', () {
      final date = DateTime(2026, 12, 10);
      final range = bookingShiftDates(date, {
        'checkInMinute': 1320, // 10:00 PM
        'checkOutMinute': 480, // 8:00 AM next day
      });
      expect(range[1].difference(range[0]), const Duration(hours: 10));
    });

    testWidgets('BookingVenueCard renders Morning+Evening without "يوم كامل" and with distinct icons',
        (tester) async {
      final venue = {
        'id': 'v_me',
        'name': 'مزرعة الفرات',
        'location': 'الرمادي',
        'category': 'farm',
        'pricingMode': 'shifts',
        'price': 100000,
        'deposit': 50000,
        'shifts': [
          {
            'id': 'shift_morning_1795817158244224',
            'name': 'الفترة الصباحية',
            'checkInMinute': 480,
            'checkOutMinute': 840,
            'price': 100000,
          },
          {
            'id': 'shift_evening_1795817158244296',
            'name': 'الفترة المسائية',
            'checkInMinute': 900,
            'checkOutMinute': 1260,
            'price': 150000,
          },
        ],
      };

      await tester.pumpWidget(
        _rtlApp(
          Scaffold(
            body: SingleChildScrollView(
              child: BookingVenueCard(venue: venue, onTap: () {}),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('صباحي'), findsOneWidget);
      expect(find.text('مسائي'), findsOneWidget);
      expect(find.text('يوم كامل'), findsNothing);
      expect(find.text('ليلي'), findsNothing);
      expect(find.byIcon(Icons.wb_sunny_rounded), findsOneWidget);
      expect(find.byIcon(Icons.wb_twilight_rounded), findsOneWidget);
    });

    testWidgets('BookingVenueEditor saves Morning+Evening+Night without fullDay and reloads cleanly',
        (tester) async {
      tester.view.physicalSize = const Size(900, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      Map<String, dynamic>? savedPayload;
      final venueData = {
        'ownerId': 'owner_1',
        'name': 'شاليه الصباح والمساء',
        'location': 'الحبانية',
        'category': 'chalet',
        'pricingMode': 'shifts',
        'deposit': 50000,
        'terms': 'الالتزام بالمواعيد المحددة',
        'cancellationPolicy': {
          'freeCancellationHours': 24,
          'lateRefundPercent': 50,
        },
        'latitude': 33.42,
        'longitude': 43.30,
        'shifts': [
          {
            'id': 'shift_morning_1795817158244224',
            'name': 'الفترة الصباحية',
            'checkInMinute': 480,
            'checkOutMinute': 840,
            'price': 100000,
          },
          {
            'id': 'shift_evening_1795817158244296',
            'name': 'الفترة المسائية',
            'checkInMinute': 900,
            'checkOutMinute': 1260,
            'price': 150000,
          },
        ],
      };

      await tester.pumpWidget(
        _rtlApp(
          BookingVenueEditor(
            venueId: 'v_shift_test',
            ownerMode: true,
            data: venueData,
            onSaved: () {},
            call: (name, data) async {
              if (name == 'saveBookingVenue') {
                savedPayload = Map<String, dynamic>.from(data);
                return {'id': 'v_shift_test'};
              }
              return {};
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('الأسعار والفترات'));
      await tester.pumpAndSettle();

      expect(find.text('الفترة الصباحية'), findsOneWidget);
      expect(find.text('الفترة المسائية'), findsOneWidget);
      expect(find.text('الفترة الليلية'), findsOneWidget);
      expect(find.text('اليوم الكامل'), findsOneWidget);

      // All 4 switches: morning=true, evening=true, night=false, fullDay=false
      final switches = find.byType(Switch);
      expect(switches, findsNWidgets(4));
      expect(tester.widget<Switch>(switches.at(0)).value, isTrue);
      expect(tester.widget<Switch>(switches.at(1)).value, isTrue);
      expect(tester.widget<Switch>(switches.at(2)).value, isFalse);
      expect(tester.widget<Switch>(switches.at(3)).value, isFalse);

      // Enable Night shift as well (still keeping Full Day disabled)
      await tester.ensureVisible(switches.at(2));
      await tester.tap(switches.at(2));
      await tester.pumpAndSettle();

      await tester.tap(find.text('حفظ بيانات المكان'));
      await tester.pumpAndSettle();

      expect(savedPayload, isNotNull);
      final savedShifts =
          List<Map<String, dynamic>>.from(savedPayload!['shifts'] as List);
      expect(savedShifts.length, 3);
      expect(savedShifts.map((s) => s['kind']).toList(),
          ['morning', 'evening', 'night']);
      expect(savedShifts.any((s) => s['kind'] == 'full_day'), isFalse);

      // Verify Venue Details Prices shows only these 3 shifts with distinct icons
      final refreshedVenue = {...venueData, 'shifts': savedShifts};
      await tester.pumpWidget(
        _rtlApp(
          Scaffold(
            body: SingleChildScrollView(
              child: BookingVenuePrices(venue: refreshedVenue),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('الفترة الصباحية'), findsOneWidget);
      expect(find.text('الفترة المسائية'), findsOneWidget);
      expect(find.text('الفترة الليلية'), findsOneWidget);
      expect(find.text('يوم كامل'), findsNothing);
      expect(find.byIcon(Icons.wb_sunny_rounded), findsOneWidget);
      expect(find.byIcon(Icons.wb_twilight_rounded), findsOneWidget);
      expect(find.byIcon(Icons.nights_stay_rounded), findsOneWidget);
    });

    testWidgets('BookingRequestScreen prevents booking disabled shifts and shows only enabled shifts',
        (tester) async {
      tester.view.physicalSize = const Size(900, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = MemoryIntentStore();
      // Simulate a stale saved intent referencing a now-disabled fullDay shift!
      await store.save('cust_1', 'v_me_only', {
        'shiftId': 'shift_fullday_disabled',
        'start': DateTime.now().add(const Duration(days: 2)).millisecondsSinceEpoch,
        'end': DateTime.now().add(const Duration(days: 2, hours: 15)).millisecondsSinceEpoch,
        'price': 250000,
      });

      final venue = {
        'id': 'v_me_only',
        'name': 'شاليه الصباح والمساء فقط',
        'location': 'الرمادي',
        'category': 'chalet',
        'pricingMode': 'shifts',
        'price': 100000,
        'deposit': 50000,
        'terms': 'الالتزام بالوقت',
        'active': true,
        'verificationStatus': 'verified',
        'cancellationPolicy': {
          'freeCancellationHours': 24,
          'lateRefundPercent': 50,
        },
        'shifts': [
          {
            'id': 'shift_morning_1795817158244224',
            'kind': 'morning',
            'name': 'الفترة الصباحية',
            'checkInMinute': 480,
            'checkOutMinute': 840,
            'price': 100000,
          },
          {
            'id': 'shift_evening_1795817158244296',
            'kind': 'evening',
            'name': 'الفترة المسائية',
            'checkInMinute': 900,
            'checkOutMinute': 1260,
            'price': 150000,
          },
        ],
      };

      await tester.pumpWidget(
        _rtlApp(
          BookingRequestScreen(
            venueId: 'v_me_only',
            venue: venue,
            intentStore: store,
            currentUserId: () => 'cust_1',
            call: (name, data) async => {'slots': []},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Should NOT jump to step 3 confirmation for the disabled shift!
      expect(find.text('إعادة التحقق من الطلب'), findsNothing);

      // Go to Step 1 (Choose date & shift)
      await tester.tap(find.text('احجز الآن'));
      await tester.pumpAndSettle();

      expect(find.text('الفترة الصباحية'), findsOneWidget);
      expect(find.text('الفترة المسائية'), findsOneWidget);
      expect(find.text('الفترة الليلية'), findsNothing);
      expect(find.text('يوم كامل'), findsNothing);
    });
  });

  group('Payment Accounts Settings Validation, Normalization & Clear/Disable', () {
    testWidgets('Normalizes Arabic digits, validates empty enabled channel, saves, re-fetches, and supports clear+disable',
        (tester) async {
      tester.view.physicalSize = const Size(900, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var state = <String, dynamic>{
        'revision': 0,
        'methods': {
          'qicard': {'number': '', 'enabled': false},
          'zaincash': {'number': '', 'enabled': false},
          'manual': {'number': '', 'enabled': false},
        },
      };
      int getCount = 0;

      Future<Map<String, dynamic>> fakeCall(
          String name, Map<String, dynamic> data) async {
        if (name == 'getPaymentAccountSettings') {
          getCount++;
          return {
            'revision': state['revision'],
            'methods': {
              for (final k in ['qicard', 'zaincash', 'manual'])
                k: Map<String, dynamic>.from(state['methods'][k] as Map),
            },
          };
        }
        if (name == 'savePaymentAccountSettings') {
          final m = data['methods'] as Map<String, dynamic>;
          state = {
            'revision': (state['revision'] as int) + 1,
            'methods': {
              for (final k in ['qicard', 'zaincash', 'manual'])
                k: Map<String, dynamic>.from(m[k] as Map),
            },
          };
          return {'ok': true};
        }
        throw UnimplementedError(name);
      }

      await tester.pumpWidget(
        _rtlApp(PaymentAccountSettingsScreen(call: fakeCall)),
      );
      await tester.pumpAndSettle();
      expect(getCount, 1);

      // Try enabling Qi Card without entering number -> blocked cleanly
      final switches = find.byType(SwitchListTile);
      await tester.tap(switches.at(0));
      await tester.pumpAndSettle();
      await tester.tap(find.text('حفظ حساب كي'));
      await tester.pumpAndSettle();
      expect(find.text('يرجى إدخال رقم بطاقة كي قبل تفعيل الوسيلة.'),
          findsOneWidget);
      expect(state['revision'], 0);

      // Enter Arabic digits for Qi Card and Zain Cash -> normalized to ASCII & saved + re-fetched!
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), '٧٠٦٦١٣٥٣٢٣');
      await tester.enterText(fields.at(1), '٠٧٧٠١٢٣٤٥٦٧');
      await tester.ensureVisible(switches.at(1));
      await tester.tap(switches.at(1));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('حفظ حسابات الدفع'));
      await tester.tap(find.text('حفظ حسابات الدفع'));
      await tester.pumpAndSettle();

      expect(state['revision'], 1);
      expect(state['methods']['qicard']['number'], '7066135323');
      expect(state['methods']['zaincash']['number'], '07701234567');
      expect(getCount, 2); // re-fetched from server after save!

      // Clear & disable Qi Card via clear button
      final clearBtns = find.text('مسح الرقم وتعطيل الوسيلة');
      expect(clearBtns, findsNWidgets(2));
      await tester.ensureVisible(clearBtns.first);
      await tester.tap(clearBtns.first);
      await tester.pumpAndSettle();

      expect(state['revision'], 2);
      expect(state['methods']['qicard'], {'number': '', 'enabled': false});
      expect(state['methods']['zaincash'],
          {'number': '07701234567', 'enabled': true});
    });
  });

  group('Booking Reels Optional Venue Linking & Conditional "احجز" Button', () {
    final publishedVenues = [
      {
        'id': 'venue_published_1',
        'name': 'شاليه الحبانية الذهبي',
        'location': 'الحبانية',
        'category': 'chalet',
        'price': 120000,
        'deposit': 50000,
        'active': true,
        'verificationStatus': 'verified',
      },
      {
        'id': 'venue_published_2',
        'name': 'مزرعة الفرات الملكية',
        'location': 'الرمادي',
        'category': 'farm',
        'price': 200000,
        'deposit': 50000,
        'active': true,
        'verificationStatus': 'approved',
      },
      {
        'id': 'venue_unpublished_pending',
        'name': 'شاليه قيد المراجعة المخفي',
        'location': 'الفلوجة',
        'category': 'chalet',
        'price': 90000,
        'active': false,
        'verificationStatus': 'pending',
      },
    ];

    testWidgets('Admin can publish standalone reel WITHOUT venue (strictly optional)',
        (tester) async {
      tester.view.physicalSize = const Size(900, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      Map<String, dynamic>? savedPayload;
      await tester.pumpWidget(
        _rtlApp(
          BookingReelEditorScreen(
            loadPublishedVenues: () async => publishedVenues,
            onSaveReel: (payload, {reelId}) async {
              savedPayload = payload;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('ربط بمكان حجز (اختياري)'), findsOneWidget);
      expect(find.text('إعلان مستقل (غير مرتبط بمكان حجز)'), findsOneWidget);

      await tester.enterText(
          find.widgetWithText(TextFormField, 'عنوان الريل *'),
          'إعلان عروض الصيف');
      await tester.tap(find.text('رابط فيديو خارجي'));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.widgetWithText(TextFormField, 'رابط الفيديو الخارجي *'),
          'https://example.com/ad.mp4');

      await tester.ensureVisible(find.text('نشر الريل الجديد'));
      await tester.tap(find.text('نشر الريل الجديد'));
      await tester.pumpAndSettle();

      expect(savedPayload, isNotNull);
      expect(savedPayload!['title'], 'إعلان عروض الصيف');
      expect(savedPayload!['venueId'], '');
      expect(savedPayload!['venueName'], '');
      expect(savedPayload!['rawVenue'], isEmpty);
    });

    testWidgets('Admin venue picker shows ONLY published venues, supports search, linking, changing, and unlinking',
        (tester) async {
      tester.view.physicalSize = const Size(900, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      Map<String, dynamic>? savedPayload;
      await tester.pumpWidget(
        _rtlApp(
          BookingReelEditorScreen(
            loadPublishedVenues: () async => publishedVenues,
            onSaveReel: (payload, {reelId}) async {
              savedPayload = payload;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open venue picker
      await tester.ensureVisible(
          find.byKey(const ValueKey('reel-pick-venue-btn')));
      await tester.tap(find.byKey(const ValueKey('reel-pick-venue-btn')));
      await tester.pumpAndSettle();

      // Published venues shown; pending/inactive venue MUST NOT be listed!
      expect(find.text('شاليه الحبانية الذهبي'), findsOneWidget);
      expect(find.text('مزرعة الفرات الملكية'), findsOneWidget);
      expect(find.text('شاليه قيد المراجعة المخفي'), findsNothing);

      // Search by venue name
      await tester.enterText(
          find.byKey(const ValueKey('reel-venue-picker-search')), 'الفرات');
      await tester.pumpAndSettle();
      expect(find.text('مزرعة الفرات الملكية'), findsOneWidget);
      expect(find.text('شاليه الحبانية الذهبي'), findsNothing);

      // Select venue_published_2
      await tester.tap(find.text('مزرعة الفرات الملكية'));
      await tester.pumpAndSettle();

      expect(find.text('مزرعة الفرات الملكية'), findsOneWidget);
      expect(find.byKey(const ValueKey('reel-change-venue-btn')), findsOneWidget);
      expect(find.byKey(const ValueKey('reel-unlink-venue-btn')), findsOneWidget);

      await tester.enterText(
          find.widgetWithText(TextFormField, 'عنوان الريل *'),
          'جولة في مزرعة الفرات');
      await tester.tap(find.text('رابط فيديو خارجي'));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.widgetWithText(TextFormField, 'رابط الفيديو الخارجي *'),
          'https://example.com/farm.mp4');

      await tester.ensureVisible(find.text('نشر الريل الجديد'));
      await tester.tap(find.text('نشر الريل الجديد'));
      await tester.pumpAndSettle();

      expect(savedPayload, isNotNull);
      expect(savedPayload!['venueId'], 'venue_published_2');
      expect(savedPayload!['venueName'], 'مزرعة الفرات الملكية');

      // Now reopen in edit mode -> change venue -> unlink venue
      Map<String, dynamic>? updatedPayload;
      await tester.pumpWidget(
        _rtlApp(
          BookingReelEditorScreen(
            key: const ValueKey('edit_linked_reel'),
            reelId: 'reel_1',
            existing: const {
              'title': 'جولة في مزرعة الفرات',
              'videoUrl': 'https://example.com/farm.mp4',
              'venueId': 'venue_published_2',
              'venueName': 'مزرعة الفرات الملكية',
              'active': true,
            },
            loadPublishedVenues: () async => publishedVenues,
            onSaveReel: (payload, {reelId}) async {
              updatedPayload = payload;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Change venue to venue_published_1
      await tester.ensureVisible(
          find.byKey(const ValueKey('reel-change-venue-btn')));
      await tester.tap(find.byKey(const ValueKey('reel-change-venue-btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('شاليه الحبانية الذهبي'));
      await tester.pumpAndSettle();
      expect(find.text('شاليه الحبانية الذهبي'), findsOneWidget);

      // Unlink venue -> reverts to standalone
      await tester.ensureVisible(
          find.byKey(const ValueKey('reel-unlink-venue-btn')));
      await tester.tap(find.byKey(const ValueKey('reel-unlink-venue-btn')));
      await tester.pumpAndSettle();
      expect(find.text('إعلان مستقل (غير مرتبط بمكان حجز)'), findsOneWidget);

      await tester.ensureVisible(find.text('حفظ التعديلات'));
      await tester.tap(find.text('حفظ التعديلات'));
      await tester.pumpAndSettle();

      expect(updatedPayload, isNotNull);
      expect(updatedPayload!['venueId'], '');
      expect(updatedPayload!['venueName'], '');
    });

    testWidgets('BookingReelsScreen shows "احجز" ONLY for linked valid venue, opens EXACT venue, and hides it for standalone, legacy, and deleted venues',
        (tester) async {
      final linkedReel = BookingReelItem(
        id: 'reel_linked',
        venueId: 'venue_published_1',
        ownerId: 'admin_1',
        title: 'عرض شاليه الحبانية',
        venueName: 'شاليه الحبانية الذهبي',
        category: 'chalet',
        location: 'الحبانية',
        price: 120000,
        videoUrl: 'https://example.com/v1.mp4',
        createdAt: DateTime(2026, 12, 1),
        venueAvailable: true,
      );

      final standaloneReel = BookingReelItem.fromMap('reel_ad', {
        'title': 'إعلان منصة عقارات الأنبار',
        'description': 'أفضل العروض العقارية',
        'videoUrl': 'https://example.com/ad.mp4',
        'venueId': '',
        'venueName': '',
      });

      final legacyReelNoVenueId = BookingReelItem.fromMap('reel_legacy', {
        'title': 'ريل قديم بدون venueId',
        'videoUrl': 'https://example.com/legacy.mp4',
      });

      expect(linkedReel.hasLinkedVenue, isTrue);
      expect(standaloneReel.hasLinkedVenue, isFalse);
      expect(legacyReelNoVenueId.hasLinkedVenue, isFalse);

      // 1. Linked reel shows "احجز" and tapping opens EXACT linked venueId!
      String? openedVenueId;
      await tester.pumpWidget(
        _rtlApp(
          BookingReelsScreen(
            initialReels: [linkedReel],
            loadVenue: (vid) async => publishedVenues
                .where((v) => v['id'] == vid)
                .firstOrNull,
            bookingPageBuilder: (vid, venue) {
              openedVenueId = vid;
              return Scaffold(body: Text('OPENED:${venue['name']}'));
            },
          ),
        ),
      );
      await tester.pump();

      expect(find.text('احجز'), findsOneWidget);
      await tester.tap(find.text('احجز'));
      await tester.pumpAndSettle();
      expect(openedVenueId, 'venue_published_1');
      expect(find.text('OPENED:شاليه الحبانية الذهبي'), findsOneWidget);

      // 2. Standalone reel hides "احجز" completely (no disabled button!)
      await tester.pumpWidget(
        _rtlApp(
          BookingReelsScreen(
            key: const ValueKey('standalone_viewer'),
            initialReels: [standaloneReel],
          ),
        ),
      );
      await tester.pump();
      expect(find.text('إعلان منصة عقارات الأنبار'), findsOneWidget);
      expect(find.text('احجز'), findsNothing);
      expect(find.byType(FilledButton), findsNothing);

      // 3. Legacy reel without venueId renders safely without "احجز"
      await tester.pumpWidget(
        _rtlApp(
          BookingReelsScreen(
            key: const ValueKey('legacy_viewer'),
            initialReels: [legacyReelNoVenueId],
          ),
        ),
      );
      await tester.pump();
      expect(find.text('ريل قديم بدون venueId'), findsOneWidget);
      expect(find.text('احجز'), findsNothing);

      // 4. Venue deleted/unpublished after load -> tapping "احجز" handles gracefully & hides button
      bool navigated = false;
      await tester.pumpWidget(
        _rtlApp(
          BookingReelsScreen(
            key: const ValueKey('deleted_venue_viewer'),
            initialReels: [linkedReel],
            loadVenue: (_) async => null, // Venue was deleted!
            bookingPageBuilder: (vid, venue) {
              navigated = true;
              return const Scaffold(body: Text('SHOULD NOT OPEN'));
            },
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('احجز'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(navigated, isFalse);
      expect(find.text('عذراً، هذا المكان غير متاح للحجز حالياً.'), findsOneWidget);
      expect(find.text('احجز'), findsNothing);

      // 5. resolveLinkedVenues hides "احجز" automatically for deleted/unpublished venues
      final resolved = await BookingReelItem.resolveLinkedVenues(
        [
          linkedReel,
          linkedReel.copyWith(venueId: 'venue_unpublished_pending'),
          linkedReel.copyWith(venueId: 'venue_deleted_999'),
          standaloneReel,
        ],
        loadVenue: (vid) async =>
            publishedVenues.where((v) => v['id'] == vid).firstOrNull,
      );
      expect(resolved[0].hasLinkedVenue, isTrue);
      expect(resolved[1].hasLinkedVenue, isFalse);
      expect(resolved[2].hasLinkedVenue, isFalse);
      expect(resolved[3].hasLinkedVenue, isFalse);
    });
  });
}
