import 'dart:async';
import '../../services/push_migration.dart';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';

String presenceDatabaseUrlForProject(String projectId, String? configuredUrl) {
  if (projectId == 'aqar-9f3f9') {
    return 'https://aqar-9f3f9-default-rtdb.asia-southeast1.firebasedatabase.app';
  }
  final uri = Uri.tryParse(configuredUrl ?? '');
  final host = uri?.host ?? '';
  final projectHost = host == '$projectId.firebaseio.com' ||
      (host.startsWith('$projectId-default-rtdb.') &&
          host.endsWith('.firebasedatabase.app'));
  if (uri?.scheme != 'https' || !projectHost || uri!.userInfo.isNotEmpty) {
    throw StateError('Realtime Database is not configured for this project');
  }
  return configuredUrl!;
}

class PresenceService {
  PresenceService(
      {FirebaseDatabase? database,
      FirebaseFunctions? functions,
      FirebaseAuth? auth,
      Duration Function()? elapsed})
      : _database = database ?? _defaultDatabase(),
        _functions = functions,
        _auth = auth,
        _elapsed = elapsed ?? (Stopwatch()..start()).elapsedGetter;

  @visibleForTesting
  PresenceService.unavailable({
    FirebaseFunctions? functions,
    FirebaseAuth? auth,
    Duration Function()? elapsed,
  })  : _database = null,
        _functions = functions,
        _auth = auth,
        _elapsed = elapsed ?? (Stopwatch()..start()).elapsedGetter;

  @visibleForTesting
  static String? resolveOptionalDatabaseUrl(
      String projectId, String? configuredUrl) {
    if (PushMigration.isolated) {
      return 'https://aqar-fcm-test-20261014-default-rtdb.firebaseio.com';
    }
    try {
      return presenceDatabaseUrlForProject(projectId, configuredUrl);
    } on StateError {
      if (projectId == 'aqar-9f3f9') rethrow;
      return null;
    }
  }

  static FirebaseDatabase? _defaultDatabase() {
    final app = Firebase.app();
    final url = resolveOptionalDatabaseUrl(
      app.options.projectId,
      app.options.databaseURL,
    );
    if (url == null) return null;
    return FirebaseDatabase.instanceFor(app: app, databaseURL: url);
  }

  final FirebaseDatabase? _database;
  bool get isAvailable => _database != null;
  final FirebaseFunctions? _functions;
  final FirebaseAuth? _auth;
  final Duration Function() _elapsed;
  static const dashboardAuthorizationTtl = Duration(minutes: 10);
  String? _authorizedUid;
  Duration? _authorizedAt;
  String? _authorizingUid;
  Future<void>? _authorization;
  int _authorizationEpoch = 0;

  void invalidateDashboardAuthorization() {
    ++_authorizationEpoch;
    _authorizedUid = null;
    _authorizedAt = null;
  }

  Future<void> _ensureDashboardAuthorization() async {
    if (PushMigration.isolated) {
      throw StateError('Presence dashboard unavailable in FCM staging');
    }
    final user = (_auth ?? FirebaseAuth.instance).currentUser;
    if (user == null || user.isAnonymous) {
      invalidateDashboardAuthorization();
      throw StateError('Authenticated dashboard access is required');
    }
    final uid = user.uid;
    if (_authorizedUid == uid &&
        _authorizedAt != null &&
        _elapsed() - _authorizedAt! < dashboardAuthorizationTtl) {
      return;
    }
    if (_authorizingUid == uid && _authorization != null) {
      await _authorization;
      if ((_auth ?? FirebaseAuth.instance).currentUser?.uid != uid) {
        throw StateError('Dashboard account changed during authorization');
      }
      return;
    }
    invalidateDashboardAuthorization();
    final epoch = _authorizationEpoch;
    _authorizingUid = uid;
    late final Future<void> operation;
    operation = (_functions ?? FirebaseFunctions.instance)
        .httpsCallable('authorizePresenceDashboard')
        .call()
        .then<void>((_) {
      if (_authorizationEpoch == epoch &&
          (_auth ?? FirebaseAuth.instance).currentUser?.uid == uid) {
        _authorizedUid = uid;
        _authorizedAt = _elapsed();
      }
    }).whenComplete(() {
      if (identical(_authorization, operation)) {
        _authorization = null;
        _authorizingUid = null;
      }
    });
    _authorization = operation;
    await operation;
    if (_authorizationEpoch != epoch ||
        (_auth ?? FirebaseAuth.instance).currentUser?.uid != uid) {
      throw StateError('Dashboard account changed during authorization');
    }
  }

  DatabaseReference? _connection;
  final _ownedConnections = <DatabaseReference>[];
  StreamSubscription<DatabaseEvent>? _connectedSubscription;
  StreamSubscription<DatabaseEvent>? _ownConnectionSubscription;
  Future<void> _publication = Future.value();
  String? _uid;
  int _generation = 0;
  bool _connected = false;
  bool _published = false;
  bool _publishing = false;
  StreamSubscription<DatabaseEvent>? _transportSubscription;
  bool? _transportConnected;
  // Share one local .info observer between publishing and the dashboard.
  // Cancel the SDK subscription when the last consumer leaves.
  late final StreamController<DatabaseEvent> _transport =
      StreamController<DatabaseEvent>.broadcast(
    onListen: () {
      final db = _database;
      if (db == null) return;
      _transportSubscription = db.ref('.info/connected').onValue.listen(
        (event) {
          _transportConnected = event.snapshot.value == true;
          _transport.add(event);
        },
        onError: (Object error, StackTrace stack) =>
            _transport.addError(error, stack),
      );
    },
    onCancel: () {
      final subscription = _transportSubscription;
      _transportSubscription = null;
      _transportConnected = null;
      unawaited(subscription?.cancel() ?? Future<void>.value());
    },
  );

  Future<void> connect(String uid) async {
    final db = _database;
    if (PushMigration.isolated || db == null) return;
    if (_uid == uid && _connectedSubscription != null) {
      if (_connection != null) _publish(_connection!, _generation);
      return;
    }
    await disconnect();
    await db.goOnline();
    _uid = uid;
    final generation = ++_generation;
    _connectedSubscription = _transport.stream.listen((event) {
      final wasConnected = _connected;
      _connected = event.snapshot.value == true;
      if (!_connected) {
        _published = false;
        return;
      }
      if (!wasConnected) _beginConnection(uid, generation);
    }, onError: (Object error, StackTrace stack) => _log(error, stack));
    // A dashboard subscriber may already have received the initial event.
    _connected = _transportConnected == true;
    if (_connected) _beginConnection(uid, generation);
  }

  void _beginConnection(String uid, int generation) {
    final db = _database;
    if (generation != _generation || db == null) return;
    // Rotate on every physical reconnect: delayed cleanup from an old socket
    // must never remove its replacement's connection.
    final ref = db.ref('presence/$uid/connections').push();
    _connection = ref;
    _ownedConnections.add(ref);
    _published = false;
    _publishing = false;
    unawaited(_ownConnectionSubscription?.cancel() ?? Future<void>.value());
    _ownConnectionSubscription = ref.onValue.listen(
      (_) {},
      onError: (Object error, StackTrace stack) => _log(error, stack),
    );
    _publish(ref, generation);
  }

  void _publish(DatabaseReference ref, int generation) {
    if (!_connected ||
        _published ||
        _publishing ||
        generation != _generation ||
        ref != _connection) {
      return;
    }
    _publishing = true;
    _publication = _publication
        .then<void>((_) async {
          if (generation != _generation || ref != _connection) return;
          await ref.onDisconnect().remove();
          if (generation != _generation || ref != _connection) return;
          await ref.set(ServerValue.timestamp);
          if (generation != _generation || ref != _connection) {
            await ref.remove();
          } else {
            _published = true;
          }
        })
        .catchError((Object error, StackTrace stack) => _log(error, stack))
        .whenComplete(() {
          if (generation == _generation && ref == _connection) {
            _publishing = false;
          }
        });
  }

  Future<void> disconnect() async {
    ++_generation;
    _connected = false;
    _published = false;
    _publishing = false;
    final uid = _uid;
    final owned = List<DatabaseReference>.of(_ownedConnections);
    _ownedConnections.clear();
    _connection = null;
    _uid = null;
    await _connectedSubscription?.cancel();
    _connectedSubscription = null;
    await _ownConnectionSubscription?.cancel();
    _ownConnectionSubscription = null;
    final db = _database;
    if (uid == null || owned.isEmpty || db == null) return;
    try {
      // Let any pending registration finish before removing/cancelling it.
      await _publication.timeout(const Duration(seconds: 5));
      await db.ref('presence/$uid/connections').update({
        for (final ref in owned) ref.key!: null,
      }).timeout(const Duration(seconds: 5));
      await Future.wait(owned.map((ref) => ref.onDisconnect().cancel()))
          .timeout(const Duration(seconds: 5));
    } catch (error, stack) {
      _log(error, stack);
      // When offline, writes cannot be acknowledged. Close the transport while
      // still authenticated; keep the registered server cleanup as fallback.
      await db.goOffline();
    } finally {
      _publication = Future.value();
    }
  }

  Future<DateTime> serverNow() async {
    final db = _database;
    if (db == null) return DateTime.now();
    final snapshot = await db
        .ref('.info/serverTimeOffset')
        // .info is SDK-local metadata. Android get() sends it as a server
        // data path and fails with "Invalid token in path". A one-shot
        // listener uses the SDK's .info tree; first cancels on data/error.
        .onValue
        .where((event) => event.snapshot.value is num)
        .timeout(const Duration(seconds: 8))
        .first;
    final offset = snapshot.snapshot.value as num;
    return DateTime.fromMillisecondsSinceEpoch(
      DateTime.now().millisecondsSinceEpoch + offset.toInt(),
    );
  }

  Stream<int> onlineCount() async* {
    final db = _database;
    if (db == null) {
      yield 0;
      return;
    }
    try {
      // Server checks users/UID.isAdmin; clients cannot grant themselves ACLs.
      await _ensureDashboardAuthorization();
      final counter = StreamController<int>();
      int? latest;
      void reportError(Object error, StackTrace stack) {
        if (error is FirebaseException && error.code == 'permission-denied') {
          invalidateDashboardAuthorization();
        }
        _log(error, stack);
        counter.addError(error, stack);
      }

      final transport = _transport.stream.listen((event) {
        if (event.snapshot.value == true) {
          if (latest != null) counter.add(latest!);
        } else if (latest != null) {
          reportError(StateError('Live presence connection is unavailable'),
              StackTrace.current);
        }
      }, onError: reportError);
      // Objects sort after booleans; missing connections = null. Legacy/offline
      // UID nodes are excluded on the server, not downloaded and filtered.
      final data = db
          .ref('presence')
          .orderByChild('connections')
          .startAt(true)
          .onValue
          .listen((event) {
        latest = countOnlineUids(event.snapshot.value);
        if (_transportConnected == true) {
          counter.add(latest!);
        } else {
          reportError(StateError('Live presence connection is unavailable'),
              StackTrace.current);
        }
      }, onError: reportError);
      try {
        yield* counter.stream;
      } finally {
        await Future.wait([data.cancel(), transport.cancel()]);
        await counter.close();
      }
    } catch (error, stack) {
      _log(error, stack);
      Error.throwWithStackTrace(error, stack);
    }
  }

  @visibleForTesting
  static int countOnlineUids(Object? value) {
    if (value is! Map) return 0;
    return value.values.where((node) {
      if (node is! Map) return false;
      final connections = node['connections'];
      return connections is Map &&
          connections.values.any((connection) => connection is num);
    }).length;
  }

  static void _log(Object error, StackTrace stack) {
    debugPrint('Presence failed: $error');
    debugPrintStack(stackTrace: stack);
  }
}

extension on Stopwatch {
  Duration Function() get elapsedGetter => () => elapsed;
}
