import 'package:flutter_test/flutter_test.dart';
import 'package:aqar/analytics/services/app_activity_service.dart';
import 'package:aqar/analytics/services/presence_service.dart';
import 'package:aqar/analytics/services/visit_tracking_service.dart';
import 'package:aqar/services/password_auth_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class _StubAuth implements FirebaseAuth {
  @override
  User? get currentUser => null;
  @override
  Stream<User?> authStateChanges() => const Stream<User?>.empty();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubFirestore implements FirebaseFirestore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const staging = 'aqar-bookings-test-20261009';
  const production =
      'https://aqar-9f3f9-default-rtdb.asia-southeast1.firebasedatabase.app';
  test('non-production presence cannot fall back to production RTDB', () {
    expect(() => presenceDatabaseUrlForProject(staging, null), throwsStateError);
    expect(() => presenceDatabaseUrlForProject(staging, production),
        throwsStateError);
    expect(
        () => presenceDatabaseUrlForProject(staging,
            'https://$staging-default-rtdb.europe-west3.firebasedatabase.app.evil.invalid'),
        throwsStateError);
  });
  test('presence retains its project endpoint and existing production default',
      () {
    const url =
        'https://$staging-default-rtdb.europe-west3.firebasedatabase.app';
    expect(presenceDatabaseUrlForProject(staging, url), url);
    expect(presenceDatabaseUrlForProject('aqar-9f3f9', null), production);
  });
  test('optional non-production RTDB returns null while production stays intact',
      () {
    expect(PresenceService.resolveOptionalDatabaseUrl(staging, null), isNull);
    expect(
        PresenceService.resolveOptionalDatabaseUrl('aqar-9f3f9', null), production);
    const stagingRtdb =
        'https://$staging-default-rtdb.europe-west3.firebasedatabase.app';
    expect(PresenceService.resolveOptionalDatabaseUrl(staging, stagingRtdb),
        stagingRtdb);
  });
  test('unavailable presence degrades safely without blocking sign-in flow',
      () async {
    final presence = PresenceService.unavailable();
    expect(presence.isAvailable, isFalse);
    await presence.connect('u1');
    await presence.disconnect();
    expect(await presence.serverNow(), isA<DateTime>());
    expect(await presence.onlineCount().first, 0);

    final activity = AppActivityService(
      auth: _StubAuth(),
      visits: VisitTrackingService(firestore: _StubFirestore()),
      presence: presence,
    );
    await activity.beginSignIn();
    await activity.finishSignIn();
    expect(const AuthFailure('كلمة المرور غير صحيحة').message,
        'كلمة المرور غير صحيحة');
  });
}
