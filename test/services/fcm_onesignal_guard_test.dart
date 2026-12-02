import 'package:aqar/services/fcm_service.dart';
import 'package:aqar/services/password_auth_service.dart';
import 'package:aqar/services/push_token_sync.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('OneSignal initialized preserves optIn, subscription ID, and token',
      () async {
    var optInCalled = false;
    final res = await FCMService.syncOneSignalBridgeState(
      oneSignalInitialized: true,
      notificationsAllowed: true,
      isIos: false,
      isOptedIn: () async => false,
      optIn: () async => optInCalled = true,
      readOneSignalId: () async => 'os-sub-123',
      readOneSignalToken: () async => 'os-tok-456',
      readApnsToken: () async => null,
    );

    expect(optInCalled, isTrue);
    expect(res.optedIn, isTrue);
    expect(res.oneSignalId, 'os-sub-123');
    expect(res.providerToken, 'os-tok-456');
  });

  test('OneSignal not initialized skips all OneSignal SDK calls safely',
      () async {
    Future<Never> failIfCalled() =>
        throw StateError('Must call initWithContext before use');

    final res = await FCMService.syncOneSignalBridgeState(
      oneSignalInitialized: false,
      notificationsAllowed: true,
      isIos: false,
      isOptedIn: failIfCalled,
      optIn: failIfCalled,
      readOneSignalId: failIfCalled,
      readOneSignalToken: failIfCalled,
      readApnsToken: () async => null,
    );

    expect(res.optedIn, isFalse);
    expect(res.oneSignalId, isNull);
    expect(res.providerToken, isNull);
  });

  test('FCM token sync still succeeds when OneSignal ID is null', () async {
    final writes = <Map<String, dynamic>>[];
    await synchronizePushTokens(
      currentUserId: () => 'uid-1',
      readOneSignalId: () async => null,
      readFcmToken: () async => 'fcm-token-abc',
      write: (uid, fields) async => writes.add({'uid': uid, ...fields}),
      onError: (provider, error) =>
          fail('Unexpected provider error $provider: $error'),
    );

    expect(writes, hasLength(1));
    expect(writes.single['uid'], 'uid-1');
    expect(writes.single['fcmToken'], 'fcm-token-abc');
    expect(writes.single.containsKey('oneSignalId'), isFalse);
  });

  test('AuthFailure remains distinct and is not masked', () {
    const failure = AuthFailure('بيانات الدخول غير صحيحة');
    expect(failure.message, 'بيانات الدخول غير صحيحة');
  });
}
