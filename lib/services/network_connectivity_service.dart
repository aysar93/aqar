import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

typedef ConnectivityProbe = Future<bool> Function();

/// خدمة مركزية لمراقبة توفر الإنترنت الفعلي على مستوى التطبيق كله.
///
/// تتحقق من الاتصال الفعلي عبر فحص أكثر من خادم/نقطة وصول بديلة حتى لا يؤدي
/// تعطل خادم واحد إلى إنذار كاذب، مع Debounce يمنع تذبذب التنبيهات.
class NetworkConnectivityService extends ChangeNotifier {
  NetworkConnectivityService({
    ConnectivityProbe? probe,
    Duration checkInterval = const Duration(seconds: 12),
    Duration debounceDuration = const Duration(milliseconds: 1200),
    Duration reconnectedNoticeDuration = const Duration(seconds: 3),
    bool autoStart = true,
  })  : _probe = probe ?? _defaultProbe,
        _checkInterval = checkInterval,
        _debounceDuration = debounceDuration,
        _reconnectedNoticeDuration = reconnectedNoticeDuration {
    if (autoStart) {
      start();
    }
  }

  static final NetworkConnectivityService instance = NetworkConnectivityService(
    autoStart: false,
  );

  final ConnectivityProbe _probe;
  final Duration _checkInterval;
  final Duration _debounceDuration;
  final Duration _reconnectedNoticeDuration;

  bool _isOnline = true;
  bool _hasCompletedInitialCheck = false;
  bool _wasEverOffline = false;
  bool _showReconnectedNotice = false;
  bool _started = false;
  bool _checking = false;
  bool _disposed = false;

  Timer? _pollTimer;
  Timer? _debounceTimer;
  Timer? _reconnectedTimer;
  bool? _pendingState;

  bool get isOnline => _isOnline;
  bool get isOffline => !_isOnline;
  bool get showReconnectedNotice => _showReconnectedNotice;

  static Future<bool> _defaultProbe() async {
    const hosts = <String>[
      'connectivitycheck.gstatic.com',
      'clients3.google.com',
      'one.one.one.one',
    ];
    for (final host in hosts) {
      try {
        final result = await InternetAddress.lookup(host).timeout(
          const Duration(seconds: 3),
        );
        if (result.isNotEmpty && result.first.rawAddress.isNotEmpty) {
          return true;
        }
      } catch (_) {
        // نجرب المضيف البديل قبل الحكم بانقطاع الإنترنت.
      }
    }
    return false;
  }

  void start() {
    if (_started || _disposed) return;
    _started = true;
    unawaited(checkNow());
    _pollTimer = Timer.periodic(_checkInterval, (_) {
      unawaited(checkNow());
    });
  }

  Future<void> checkNow() async {
    if (_checking || _disposed) return;
    _checking = true;
    try {
      final online = await _probe();
      if (_disposed) return;
      _handleProbeResult(online);
    } catch (_) {
      if (!_disposed) {
        _handleProbeResult(false);
      }
    } finally {
      _checking = false;
    }
  }

  /// يسمح بتمرير نتيجة فحص مباشرة في الاختبارات أو عند تغير حالة الشبكة.
  void reportStatus(bool online, {bool immediate = false}) {
    if (_disposed) return;
    if (immediate) {
      _debounceTimer?.cancel();
      _pendingState = null;
      _applyState(online);
      return;
    }
    _handleProbeResult(online);
  }

  void _handleProbeResult(bool online) {
    if (!_hasCompletedInitialCheck) {
      _hasCompletedInitialCheck = true;
      _applyState(online, isInitial: true);
      return;
    }

    if (online == _isOnline) {
      _debounceTimer?.cancel();
      _pendingState = null;
      return;
    }

    if (_pendingState == online && (_debounceTimer?.isActive ?? false)) {
      return;
    }

    _pendingState = online;
    _debounceTimer?.cancel();
    if (_debounceDuration <= Duration.zero) {
      _pendingState = null;
      _applyState(online);
      return;
    }
    _debounceTimer = Timer(_debounceDuration, () {
      if (_disposed) return;
      final next = _pendingState;
      _pendingState = null;
      if (next != null) {
        _applyState(next);
      }
    });
  }

  void _applyState(bool online, {bool isInitial = false}) {
    final changed = _isOnline != online;
    _isOnline = online;

    if (!online) {
      _wasEverOffline = true;
      _reconnectedTimer?.cancel();
      if (_showReconnectedNotice) {
        _showReconnectedNotice = false;
      }
      if (changed || isInitial) {
        notifyListeners();
      }
      return;
    }

    // عند الإقلاع الأول والإنترنت متوفر أصلاً: لا نُظهر إشعار عودة الاتصال.
    if (!isInitial && changed && _wasEverOffline) {
      _showReconnectedNotice = true;
      _reconnectedTimer?.cancel();
      _reconnectedTimer = Timer(_reconnectedNoticeDuration, () {
        if (_disposed) return;
        if (_showReconnectedNotice) {
          _showReconnectedNotice = false;
          notifyListeners();
        }
      });
    }

    if (changed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _pollTimer?.cancel();
    _debounceTimer?.cancel();
    _reconnectedTimer?.cancel();
    super.dispose();
  }
}
