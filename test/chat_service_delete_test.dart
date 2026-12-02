import 'package:aqar/chat/services/chat_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeUser extends Fake implements User {
  _FakeUser(this._uid);
  final String _uid;
  @override
  String get uid => _uid;
}

class _FakeAuth extends Fake implements FirebaseAuth {
  _FakeAuth(this._user);
  final User? _user;
  @override
  User? get currentUser => _user;
}

class _FakeFirestore extends Fake implements FirebaseFirestore {}

class _FakeResult<T> extends Fake implements HttpsCallableResult<T> {
  _FakeResult(this._data);
  final T _data;
  @override
  T get data => _data;
}

class _FakeCallable extends Fake implements HttpsCallable {
  _FakeCallable(this._onCall);
  final Future<dynamic> Function(dynamic parameters) _onCall;

  @override
  Future<HttpsCallableResult<T>> call<T>([dynamic parameters]) async {
    final result = await _onCall(parameters);
    return _FakeResult<T>(result as T);
  }
}

class _FakeFunctions extends Fake implements FirebaseFunctions {
  _FakeFunctions({this.onInvoke});

  String? lastCallableName;
  HttpsCallableOptions? lastOptions;
  dynamic lastParameters;
  int invokeCount = 0;
  final Future<dynamic> Function(String name, dynamic parameters)? onInvoke;

  @override
  HttpsCallable httpsCallable(String name, {HttpsCallableOptions? options}) {
    lastCallableName = name;
    lastOptions = options;
    return _FakeCallable((parameters) async {
      invokeCount++;
      lastParameters = parameters;
      if (onInvoke != null) {
        return onInvoke!(name, parameters);
      }
      return <String, dynamic>{'deleted': true};
    });
  }
}

void main() {
  test('ChatService targets us-central1 region and invokes deleteChatMessage',
      () async {
    expect(ChatService.functionsRegion, 'us-central1');
    final functions = _FakeFunctions();
    final service = ChatService(
      firestore: _FakeFirestore(),
      auth: _FakeAuth(_FakeUser('owner-1')),
      functions: functions,
    );

    await service.deleteForEveryone('owner-1', 'msg-123');

    expect(functions.invokeCount, 1);
    expect(functions.lastCallableName, 'deleteChatMessage');
    expect(functions.lastParameters, {
      'chatId': 'owner-1',
      'messageId': 'msg-123',
    });
    expect(functions.lastOptions?.timeout, const Duration(seconds: 30));
  });

  test('rejects unauthenticated and invalid identifiers before callable invocation',
      () async {
    final functions = _FakeFunctions();
    final signedOut = ChatService(
      firestore: _FakeFirestore(),
      auth: _FakeAuth(null),
      functions: functions,
    );
    await expectLater(
      signedOut.deleteForEveryone('chat-1', 'msg-1'),
      throwsA(isA<ChatDeletionException>()
          .having((e) => e.code, 'code', 'unauthenticated')),
    );

    final signedIn = ChatService(
      firestore: _FakeFirestore(),
      auth: _FakeAuth(_FakeUser('owner-1')),
      functions: functions,
    );
    for (final pair in [
      ['', 'msg-1'],
      ['   ', 'msg-1'],
      [' chat-1', 'msg-1'],
      ['chat-1 ', 'msg-1'],
      ['chat/1', 'msg-1'],
      ['chat..1', 'msg-1'],
      ['c' * 129, 'msg-1'],
      ['chat-1', ''],
      ['chat-1', ' msg-1'],
      ['chat-1', 'msg-1 '],
      ['chat-1', 'msg/1'],
      ['chat-1', 'msg..1'],
      ['chat-1', 'm' * 129],
    ]) {
      await expectLater(
        signedIn.deleteForEveryone(pair[0], pair[1]),
        throwsA(isA<ChatDeletionException>()
            .having((e) => e.code, 'code', 'invalid-argument')),
      );
    }
    expect(functions.invokeCount, 0);
  });

  test('maps FirebaseFunctionsException and raw internal failures to safe Arabic errors',
      () async {
    final cases = <String, ({String code, String serverMsg, String expected})>{
      'permission-denied-raw': (
        code: 'permission-denied',
        serverMsg: 'PERMISSION_DENIED: internal rule trace',
        expected: 'انتهت مهلة الحذف أو لا تملك صلاحية حذف هذه الرسالة',
      ),
      'permission-denied-arabic': (
        code: 'permission-denied',
        serverMsg: 'انتهت مهلة الحذف أو الرسالة ليست لك',
        expected: 'انتهت مهلة الحذف أو الرسالة ليست لك',
      ),
      'not-found': (
        code: 'not-found',
        serverMsg: 'NOT_FOUND stack trace',
        expected: 'الرسالة أو المحادثة غير متاحة حالياً',
      ),
      'unavailable': (
        code: 'unavailable',
        serverMsg: 'DNS failure internal host',
        expected: 'تعذر الاتصال بالخادم حالياً. أعد المحاولة',
      ),
      'internal': (
        code: 'internal',
        serverMsg: 'TypeError: raw JS stack leak',
        expected:
            'تعذر حذف الرسالة لدى الجميع. قد تكون المهلة انتهت أو الاتصال غير متاح',
      ),
    };

    for (final entry in cases.values) {
      final functions = _FakeFunctions(
        onInvoke: (_, __) async => throw FirebaseFunctionsException(
          code: entry.code,
          message: entry.serverMsg,
        ),
      );
      final service = ChatService(
        firestore: _FakeFirestore(),
        auth: _FakeAuth(_FakeUser('owner-1')),
        functions: functions,
      );

      await expectLater(
        service.deleteForEveryone('owner-1', 'msg-1'),
        throwsA(
          isA<ChatDeletionException>()
              .having((e) => e.code, 'code', entry.code)
              .having((e) => e.message, 'message', entry.expected),
        ),
      );
    }
  });
}
