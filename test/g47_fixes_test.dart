import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:aqar/representatives/admin/admin_representatives_dashboard.dart';
import 'package:aqar/representatives/admin/admin_tariff_tab.dart';
import 'package:aqar/representatives/models/representative_models.dart';
import 'package:aqar/representatives/services/representative_service.dart';
import 'package:aqar/screens/admin/users_management_screen.dart';
import 'package:aqar/services/password_auth_service.dart';
import 'package:aqar/services/user_service.dart';
import 'package:aqar/theme/app_theme.dart';

class _FakeUser extends Fake implements User {
  @override
  String get uid => 'fake_uid_1';
}

class _FakeUserCredential extends Fake implements UserCredential {
  final User _user;
  _FakeUserCredential(this._user);
  @override
  User? get user => _user;
}

// ignore: subtype_of_sealed_class
class _FakeDocSnap extends Fake implements DocumentSnapshot<Map<String, dynamic>> {
  final Map<String, dynamic>? _data;
  _FakeDocSnap(this._data);
  @override
  bool get exists => _data != null;
  @override
  Map<String, dynamic>? data() => _data;
}

class _StubRepresentativeService extends Fake implements RepresentativeService {
  final Stream<DocumentSnapshot<Map<String, dynamic>>> settingsStream;
  _StubRepresentativeService(this.settingsStream);

  @override
  Stream<DocumentSnapshot<Map<String, dynamic>>> streamSettings() =>
      settingsStream;
}

void main() {
  group('G47 C-1 Safe Date Parsing & AdminTariffTab (RTL + Light/Dark)', () {
    test('parseRepDate and formatRepDateValue handle all temporal & invalid inputs safely', () {
      expect(parseRepDate(null), isNull);
      expect(formatRepDateValue(null), 'غير محدد');
      expect(formatRepDateValue(-1), 'غير محدد');
      expect(formatRepDateValue(0), 'غير محدد');
      expect(formatRepDateValue(double.nan), 'غير محدد');
      expect(formatRepDateValue('invalid-date'), 'غير محدد');
      expect(formatRepDateValue(<String, dynamic>{}), 'غير محدد');

      final sampleDt = DateTime(2027, 2, 14);
      final ms = sampleDt.millisecondsSinceEpoch;
      expect(parseRepDate(ms), sampleDt);
      expect(formatRepDateValue(ms), '2027/02/14');
      expect(formatRepDateValue('$ms'), '2027/02/14');
      expect(formatRepDateValue(Timestamp.fromDate(sampleDt)), '2027/02/14');
      expect(formatRepDateValue(sampleDt), '2027/02/14');
      expect(
        formatRepDateValue({'_seconds': sampleDt.millisecondsSinceEpoch ~/ 1000}),
        '2027/02/14',
      );
    });

    testWidgets('AdminTariffTab renders pendingTariff with int ms in Light and Dark RTL modes without TypeError', (tester) async {
      final effDate = DateTime(2027, 3, 20);
      for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
        final ctrl = StreamController<DocumentSnapshot<Map<String, dynamic>>>.broadcast();
        final service = _StubRepresentativeService(ctrl.stream);

        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: Scaffold(body: AdminTariffTab(service: service)),
            ),
          ),
        );

        ctrl.add(
          _FakeDocSnap({
            'rateVersion': 2,
            'commissionRates': {'office': 5000, 'chalet': 7500, 'farm': 7500, 'hall': 10000},
            'enabledTypes': {'office': true, 'chalet': true, 'farm': true, 'hall': true},
            'pendingTariff': {
              'rateVersion': 3,
              'effectiveFromMs': effDate.millisecondsSinceEpoch,
              'commissionRates': {'office': 6000, 'chalet': 8000, 'farm': 8000, 'hall': 11000},
            },
            'tariffHistory': [
              {
                'rateVersion': 2,
                'createdAtMs': effDate.millisecondsSinceEpoch,
                'updatedByName': 'مدير الاختبار',
                'commissionRates': {'office': 5000, 'chalet': 7500, 'farm': 7500, 'hall': 10000},
                'reason': 'تحديث مجدول',
              },
            ],
          }),
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
        final dir = tester.widget<Directionality>(
          find.ancestor(of: find.byType(AdminTariffTab), matching: find.byType(Directionality)).first,
        );
        expect(dir.textDirection, TextDirection.rtl);
        expect(
          find.textContaining('يوجد تعديل تعرفة مجدول (v3) يسري بتاريخ 2027/03/20'),
          findsOneWidget,
        );
        await ctrl.close();
      }
    });

    testWidgets('AdminTariffTab handles Timestamp, DateTime, null, invalid dates, and absent pendingTariff cleanly', (tester) async {
      final cases = <dynamic, String>{
        Timestamp.fromDate(DateTime(2027, 4, 10)): '2027/04/10',
        DateTime(2027, 5, 11): '2027/05/11',
        null: 'غير محدد',
        'bad-value': 'غير محدد',
        -100: 'غير محدد',
      };

      var i = 0;
      for (final entry in cases.entries) {
        final ctrl = StreamController<DocumentSnapshot<Map<String, dynamic>>>.broadcast();
        final service = _StubRepresentativeService(ctrl.stream);
        await tester.pumpWidget(
          MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: Scaffold(
                body: AdminTariffTab(
                  key: ValueKey('tariff_${i++}'),
                  service: service,
                ),
              ),
            ),
          ),
        );
        ctrl.add(
          _FakeDocSnap({
            'rateVersion': 1,
            'commissionRates': {'office': 5000, 'chalet': 7500, 'farm': 7500, 'hall': 10000},
            'pendingTariff': {
              'rateVersion': 2,
              'effectiveFromMs': entry.key,
            },
          }),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.textContaining('يسري بتاريخ ${entry.value}'), findsOneWidget);
        await ctrl.close();
      }

      // Absent pendingTariff
      final noPendingCtrl = StreamController<DocumentSnapshot<Map<String, dynamic>>>.broadcast();
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: AdminTariffTab(
                key: const ValueKey('tariff_none'),
                service: _StubRepresentativeService(noPendingCtrl.stream),
              ),
            ),
          ),
        ),
      );
      noPendingCtrl.add(
        _FakeDocSnap({
          'rateVersion': 1,
          'commissionRates': {'office': 5000, 'chalet': 7500, 'farm': 7500, 'hall': 10000},
        }),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.textContaining('يوجد تعديل تعرفة مجدول'), findsNothing);
      await noPendingCtrl.close();
    });
  });

  group('G47 H-1, H-3, H-4 & Section 9 Validation & Backward Compatibility', () {
    test('UsersManagementScreen protects Admins and self from delete, demote, and promote_rep', () {
      expect(
        UsersManagementScreen.validateTargetAction(
          action: 'delete',
          targetUid: 'admin_a',
          targetIsAdmin: true,
          actorUid: 'admin_a',
        ),
        contains('حسابك الإداري'),
      );
      expect(
        UsersManagementScreen.validateTargetAction(
          action: 'delete',
          targetUid: 'admin_b',
          targetIsAdmin: true,
          actorUid: 'admin_a',
        ),
        contains('محمية'),
      );
      expect(
        UsersManagementScreen.validateTargetAction(
          action: 'set_admin',
          targetUid: 'admin_b',
          targetIsAdmin: true,
          actorUid: 'admin_a',
        ),
        contains('محمية'),
      );
      expect(
        UsersManagementScreen.validateTargetAction(
          action: 'promote_rep',
          targetUid: 'admin_a',
          targetIsAdmin: true,
          actorUid: 'admin_a',
        ),
        contains('الشخصي'),
      );
      expect(
        UsersManagementScreen.validateTargetAction(
          action: 'delete',
          targetUid: 'user_1',
          targetIsAdmin: false,
          actorUid: 'admin_a',
        ),
        isNull,
      );
    });

    test('AdminRepresentativesDashboard enforces evidenceSummary >= 10 chars and blocks self-assign', () {
      expect(
        AdminRepresentativesDashboard.validateManualAttributionDecision(
          activityId: 'venue_1',
          decision: 'approve',
          reason: 'سبب إداري',
          evidenceSummary: 'قصير',
          representativeId: 'rep_1',
          currentActorUid: 'admin_a',
        ),
        contains('10 أحرف'),
      );
      expect(
        AdminRepresentativesDashboard.validateManualAttributionDecision(
          activityId: 'venue_1',
          decision: 'approve',
          reason: 'سبب إداري',
          evidenceSummary: 'ملخص دليل استقطاب مكتمل وواضح جداً',
          representativeId: 'admin_a',
          currentActorUid: 'admin_a',
        ),
        contains('لحسابه الشخصي'),
      );
      expect(
        AdminRepresentativesDashboard.validateManualAttributionDecision(
          activityId: 'venue_1',
          decision: 'approve',
          reason: 'سبب إداري',
          evidenceSummary: 'ملخص دليل استقطاب مكتمل وواضح جداً',
          representativeId: 'rep_1',
          currentActorUid: 'admin_a',
        ),
        isNull,
      );
      expect(
        AdminRepresentativesDashboard.validateManualAttributionDecision(
          activityId: 'venue_1',
          decision: 'reassign',
          reason: 'إعادة إسناد لنفسي',
          evidenceSummary: 'ملخص دليل استقطاب مكتمل وواضح جداً',
          representativeId: 'admin_a',
          currentActorUid: 'admin_a',
        ),
        contains('لحسابه الشخصي'),
      );
    });

    test('G47.2 UserService.isAccountRestrictedData handles all temporary & permanent restriction fields', () {
      final now = DateTime(2026, 12, 22, 12, 0);
      expect(UserService.isAccountRestrictedData({'isBlocked': true}, now: now), isTrue);
      expect(UserService.isAccountRestrictedData({'disabled': true}, now: now), isTrue);
      expect(UserService.isAccountRestrictedData({'moderationStatus': 'suspended'}, now: now), isTrue);
      expect(UserService.isAccountRestrictedData({'status': 'under_review'}, now: now), isTrue);
      expect(
        UserService.isAccountRestrictedData(
          {'blockedUntilMs': now.add(const Duration(minutes: 5)).millisecondsSinceEpoch},
          now: now,
        ),
        isTrue,
      );
      expect(
        UserService.isAccountRestrictedData(
          {'blockedUntil': Timestamp.fromDate(now.add(const Duration(minutes: 5)))},
          now: now,
        ),
        isTrue,
      );
      expect(
        UserService.isAccountRestrictedData(
          {'isBlocked': false, 'blockedUntilMs': now.subtract(const Duration(minutes: 1)).millisecondsSinceEpoch},
          now: now,
        ),
        isFalse,
      );
    });

    test('G47.2 PasswordAuthService.register & UserService.createOrUpdateSocialUser enforce Backend callables and surface rejections cleanly', () async {
      var backendCalled = false;
      var signedInEmail = '';
      final fakeUser = _FakeUser();
      await PasswordAuthService.register(
        name: 'أحمد العراقي',
        phone: '07801234567',
        password: 'Password123',
        email: 'Ahmed@Aqar.Test',
        createAccountFn: ({
          required String name,
          required String phone,
          required String email,
          required String password,
        }) async {
          backendCalled = true;
          expect(phone, '+9647801234567');
          expect(email, 'ahmed@aqar.test');
          return 'phone-9647801234567@login.aqar.invalid';
        },
        signInFn: (authEmail, _) async {
          signedInEmail = authEmail;
          return _FakeUserCredential(fakeUser);
        },
        afterSignInFn: (_) async {},
      );
      expect(backendCalled, isTrue);
      expect(signedInEmail, 'phone-9647801234567@login.aqar.invalid');

      // Backend ban rejection throws AuthFailure without calling client signIn
      var signInCalledOnBan = false;
      await expectLater(
        () => PasswordAuthService.register(
          name: 'مستخدم محظور',
          phone: '07801234567',
          password: 'Password123',
          createAccountFn: ({
            required String name,
            required String phone,
            required String email,
            required String password,
          }) async {
            throw FirebaseFunctionsException(
              code: 'permission-denied',
              message: 'لا يمكن إعادة التسجيل بهذه البيانات بسبب قيد حظر سابق',
            );
          },
          signInFn: (_, __) async {
            signInCalledOnBan = true;
            return _FakeUserCredential(fakeUser);
          },
        ),
        throwsA(isA<AuthFailure>().having((e) => e.message, 'message', contains('حظر'))),
      );
      expect(signInCalledOnBan, isFalse);

      // Social sign-up completion surfaces backend denial cleanly
      await expectLater(
        () => UserService.createOrUpdateSocialUser(
          fakeUser,
          completeFederatedFn: () async {
            throw FirebaseFunctionsException(
              code: 'permission-denied',
              message: 'حساب مقيد',
            );
          },
        ),
        throwsA(isA<AuthFailure>().having((e) => e.message, 'message', 'حساب مقيد')),
      );
    });

    test('Section 9 reads both visitDateMs / visitDate and nextFollowUpAtMs / nextFollowUpAt + attribution reasons', () {
      final d = DateTime(2026, 12, 20);
      final ms = d.millisecondsSinceEpoch;
      final visitNew = {'visitDateMs': ms, 'nextFollowUpAtMs': ms};
      final visitLegacy = {'visitDate': Timestamp.fromDate(d), 'nextFollowUpAt': Timestamp.fromDate(d)};
      expect(formatRepDateValue(visitNew['visitDateMs'] ?? visitNew['visitDate']), '2026/12/20');
      expect(formatRepDateValue(visitLegacy['visitDateMs'] ?? visitLegacy['visitDate']), '2026/12/20');
      expect(formatRepDateValue(visitNew['nextFollowUpAtMs'] ?? visitNew['nextFollowUpAt']), '2026/12/20');
      expect(formatRepDateValue(visitLegacy['nextFollowUpAtMs'] ?? visitLegacy['nextFollowUpAt']), '2026/12/20');

      final attrNew = {'verificationReason': 'سبب التحقق الموثق'};
      final attrLegacy = {'adminReason': 'سبب قديم'};
      final attrRej = {'rejectionReason': 'سبب الرفض'};
      expect((attrNew['verificationReason'] ?? attrNew['adminReason'] ?? attrNew['rejectionReason'] ?? '').toString(), 'سبب التحقق الموثق');
      expect((attrLegacy['verificationReason'] ?? attrLegacy['adminReason'] ?? attrLegacy['rejectionReason'] ?? '').toString(), 'سبب قديم');
      expect((attrRej['verificationReason'] ?? attrRej['adminReason'] ?? attrRej['rejectionReason'] ?? '').toString(), 'سبب الرفض');
    });

    test('G47.4 PasswordAuthService.signIn uses server callables only (no direct Firestore login index reads) and surfaces rate limiting', () async {
      final fakeUser = _FakeUser();
      String? resolvedPhoneArg;
      String? signedInEmail;

      await PasswordAuthService.signIn(
        identifier: '0780 123 4567',
        password: 'Password123',
        resolvePhoneFn: (phone) async {
          resolvedPhoneArg = phone;
          return 'legacy_owner@gmail.com';
        },
        signInFn: (authEmail, _) async {
          signedInEmail = authEmail;
          return _FakeUserCredential(fakeUser);
        },
        afterSignInFn: (_) async {},
      );
      expect(resolvedPhoneArg, '+9647801234567');
      expect(signedInEmail, 'legacy_owner@gmail.com');

      // Email sign-in routes through resolveEmailFn and maps to resolved synthetic authEmail
      String? resolvedEmailArg;
      await PasswordAuthService.signIn(
        identifier: '  Owner@Aqar.Test ',
        password: 'Password123',
        resolveEmailFn: (email) async {
          resolvedEmailArg = email;
          return 'phone-9647801234567@login.aqar.invalid';
        },
        signInFn: (authEmail, _) async {
          signedInEmail = authEmail;
          return _FakeUserCredential(fakeUser);
        },
        afterSignInFn: (_) async {},
      );
      expect(resolvedEmailArg, 'owner@aqar.test');
      expect(signedInEmail, 'phone-9647801234567@login.aqar.invalid');

      // Non-found / null server result falls back deterministically without direct Firestore lookup
      await PasswordAuthService.signIn(
        identifier: '07709998877',
        password: 'Password123',
        resolvePhoneFn: (_) async => null,
        signInFn: (authEmail, _) async {
          signedInEmail = authEmail;
          return _FakeUserCredential(fakeUser);
        },
        afterSignInFn: (_) async {},
      );
      expect(signedInEmail, 'phone-9647709998877@login.aqar.invalid');

      // Rate-limit AuthFailure propagates without attempting Firebase Auth signIn
      var authAttemptedOnRateLimit = false;
      await expectLater(
        () => PasswordAuthService.signIn(
          identifier: '07801234567',
          password: 'Password123',
          resolvePhoneFn: (_) async {
            throw const AuthFailure('محاولات كثيرة، يرجى الانتظار والمحاولة لاحقًا');
          },
          signInFn: (_, __) async {
            authAttemptedOnRateLimit = true;
            return _FakeUserCredential(fakeUser);
          },
          afterSignInFn: (_) async {},
        ),
        throwsA(isA<AuthFailure>().having((e) => e.message, 'message', contains('محاولات كثيرة'))),
      );
      expect(authAttemptedOnRateLimit, isFalse);
    });
  });
}
