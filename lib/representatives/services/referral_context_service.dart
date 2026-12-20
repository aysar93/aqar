import 'dart:async';
import 'dart:convert';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/representative_models.dart';
import '../widgets/rep_ui_kit.dart';
import '../widgets/referral_status_overlay.dart';

typedef ReferralResolverFn = Future<Map<String, dynamic>?> Function(
  String referralCode,
  bool trackClick,
);

typedef ReferralAttributionFn = Future<void> Function(
  Map<String, dynamic> payload,
);

/// Persists an incoming referral code across app navigation, login, and restarts
/// so that an owner opening a referral link or entering a code never loses
/// attribution during onboarding (Office, Chalet, Farm, or Hall).
class ReferralContextService {
  static const _prefsKey = 'aqar_pending_referral_context_v1';
  static const String officialReferralBaseUrl =
      'https://aysar93.github.io/aqar-anbar/ref/';

  /// New short code format (e.g. R-7K9P2 — excludes ambiguous 0, O, 1, I, L)
  static final RegExp shortCodePattern = RegExp(r'^R-[A-HJ-NP-Z2-9]{4,8}$');

  /// Legacy referral code format (e.g. REP-AB12CD)
  static final RegExp legacyCodePattern = RegExp(r'^REP-[A-Z0-9]{4,12}$');

  /// Notifies mounted onboarding banners when a referral is captured or cleared
  /// (for example on Warm Start deep link arrival).
  static final ValueNotifier<Map<String, dynamic>?> pendingReferralNotifier =
      ValueNotifier<Map<String, dynamic>?>(null);

  static Map<String, dynamic>? _cached;
  static String? _lastCapturedCode;
  static DateTime? _lastCapturedAt;
  static const Duration _dedupeWindow = Duration(seconds: 5);
  static Future<Map<String, dynamic>?>? _inFlightReverify;
  static DateTime? _lastReverifyAttemptAt;
  static const Duration _reverifyCooldown = Duration(seconds: 15);

  /// Only transient network/timeout failures allow keeping a deep-link code in
  /// an unverified `pendingVerification` state. Functional rejections
  /// (`not-found`, `unimplemented`, `permission-denied`, etc.) are NEVER
  /// converted into pending or verified referrals.
  static bool _isTransientNetworkError(Object error) {
    if (error is TimeoutException) return true;
    if (error is FirebaseFunctionsException) {
      final code = error.code.toLowerCase();
      return code == 'unavailable' || code == 'deadline-exceeded';
    }
    return false;
  }

  /// Optional test hooks (never set in production).
  @visibleForTesting
  static ReferralResolverFn? resolverOverride;

  @visibleForTesting
  static ReferralAttributionFn? attributionOverride;

  @visibleForTesting
  static String? Function()? currentUidOverride;

  static String normalizeCode(String raw) => raw.trim().toUpperCase();

  static bool isValidReferralCodeFormat(String raw) {
    final code = normalizeCode(raw);
    return shortCodePattern.hasMatch(code) || legacyCodePattern.hasMatch(code);
  }

  /// Canonical official referral URL for QR codes and sharing.
  static String buildOfficialReferralLink(String rawCode) {
    final code = normalizeCode(rawCode);
    if (code.isEmpty) return officialReferralBaseUrl;
    return '$officialReferralBaseUrl?code=${Uri.encodeQueryComponent(code)}';
  }

  static String? _resolveCurrentUid() {
    if (currentUidOverride != null) return currentUidOverride!();
    try {
      return FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      return null;
    }
  }

  static Future<Map<String, dynamic>?> _defaultResolve(
    String code,
    bool trackClick,
  ) async {
    final res = await FirebaseFunctions.instance
        .httpsCallable('resolveReferralCode')
        .call({'referralCode': code, 'trackClick': trackClick});
    if (res.data is Map) {
      return Map<String, dynamic>.from(res.data as Map);
    }
    return null;
  }

  static Future<void> _defaultRecordAttribution(
    Map<String, dynamic> payload,
  ) async {
    await FirebaseFunctions.instance
        .httpsCallable('recordReferralAttribution')
        .call(payload);
  }

  /// Ensures that:
  /// 1. Explicit sign-out (`newUid == null`) clears any referral bound to a
  ///    signed-in user (`capturedForUid` non-empty) so it never leaks into a
  ///    subsequent guest session, while preserving guest-captured referrals
  ///    (`capturedForUid` empty) across login/signup.
  /// 2. Switching accounts (`owner_A` -> `owner_B`) immediately clears A's
  ///    referral so it never transfers to B.
  static Future<void> handleAuthUidChanged(String? newUid) async {
    final pending = await _readRawPending();
    if (pending == null) return;
    final capturedForUid = (pending['capturedForUid'] ?? '').toString().trim();
    final hasNewUid = newUid != null && newUid.isNotEmpty;

    if (!hasNewUid && capturedForUid.isNotEmpty) {
      await clearPendingReferral();
      return;
    }
    if (hasNewUid && capturedForUid.isNotEmpty && capturedForUid != newUid) {
      await clearPendingReferral();
      return;
    }
    // Bind a guest-captured referral to the newly authenticated user so it
    // stays isolated if they later sign out or switch accounts.
    if (hasNewUid && capturedForUid.isEmpty) {
      final updated = Map<String, dynamic>.from(pending)
        ..['capturedForUid'] = newUid;
      await _persist(updated);
    }
    // Opportunistically re-verify an offline-pending referral after auth settles
    // without blocking login or causing request loops.
    if (pending['verified'] != true) {
      unawaited(reverifyPendingReferralIfNeeded());
    }
  }

  static Future<Map<String, dynamic>?> _readRawPending() async {
    if (_cached != null) return Map<String, dynamic>.from(_cached!);
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic> &&
          (decoded['referralCode'] ?? '').toString().isNotEmpty) {
        _cached = decoded;
        pendingReferralNotifier.value = Map<String, dynamic>.from(decoded);
        return Map<String, dynamic>.from(decoded);
      }
    } catch (_) {}
    return null;
  }

  static Future<void> _persist(Map<String, dynamic> contextData) async {
    _cached = Map<String, dynamic>.from(contextData);
    pendingReferralNotifier.value = Map<String, dynamic>.from(contextData);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, jsonEncode(contextData));
  }

  static Future<Map<String, dynamic>?> getPendingReferral() async {
    final pending = await _readRawPending();
    if (pending == null) return null;

    final currentUid = _resolveCurrentUid();
    final hasCurrentUid = currentUid != null && currentUid.isNotEmpty;
    final capturedForUid = (pending['capturedForUid'] ?? '').toString().trim();

    // If a referral belonged to a signed-in account and no user is signed in
    // (after logout) or a different user is signed in, clear and never expose it.
    if (capturedForUid.isNotEmpty &&
        (!hasCurrentUid || capturedForUid != currentUid)) {
      await clearPendingReferral();
      return null;
    }
    return pending;
  }

  /// Captures & validates a referral code via server (`resolveReferralCode`)
  /// and saves it persistently. Once locked via deep link/QR, the owner cannot
  /// silently alter the attributed representative from the UI.
  ///
  /// Duplicate arrivals of the same referral code are deduplicated so click
  /// counters and attribution flows are never triggered twice.
  static Future<Map<String, dynamic>?> captureReferralCode(
    String rawCode, {
    String source = 'deep_link',
    bool trackClick = true,
  }) async {
    final code = normalizeCode(rawCode);
    if (!isValidReferralCodeFormat(code)) return null;

    final now = DateTime.now();
    final existing = await getPendingReferral();
    final existingCode = normalizeCode(
      (existing?['referralCode'] ?? '').toString(),
    );
    final existingInput = normalizeCode(
      (existing?['inputCode'] ?? '').toString(),
    );

    // Deduplicate identical code already stored or received moments ago
    if (existing != null &&
        (existingCode == code || existingInput == code)) {
      _lastCapturedCode = code;
      _lastCapturedAt = now;
      return existing;
    }
    if (_lastCapturedCode == code &&
        _lastCapturedAt != null &&
        now.difference(_lastCapturedAt!) < _dedupeWindow) {
      return existing;
    }

    _lastCapturedCode = code;
    _lastCapturedAt = now;

    final resolver = resolverOverride ?? _defaultResolve;
    final currentUid = _resolveCurrentUid();
    final isLinkSource = source == 'deep_link' || source == 'qr_code';

    try {
      final data = await resolver(code, trackClick);
      if (data == null || data['valid'] != true) return null;
      final canonicalCode = normalizeCode(
        (data['referralCode'] ?? code).toString(),
      );
      final contextData = <String, dynamic>{
        'referralCode': canonicalCode,
        'inputCode': code,
        'representativeName':
            (data['representativeName'] ?? 'مندوب عقارات الانبار').toString(),
        'source': source,
        'locked': isLinkSource,
        'verified': true,
        'pendingVerification': false,
        if (currentUid != null && currentUid.isNotEmpty)
          'capturedForUid': currentUid,
        'capturedAtMs': now.millisecondsSinceEpoch,
      };
      await _persist(contextData);
      return contextData;
    } catch (error) {
      // Only preserve an unverified deep-link/QR code on transient network or
      // timeout failures (`unavailable` / `deadline-exceeded`). Never persist
      // `not-found`, `unimplemented`, `permission-denied`, or manual entries.
      if (!isLinkSource || !_isTransientNetworkError(error)) return null;
      final contextData = <String, dynamic>{
        'referralCode': code,
        'inputCode': code,
        'representativeName': '',
        'source': source,
        'locked': true,
        'verified': false,
        'pendingVerification': true,
        if (currentUid != null && currentUid.isNotEmpty)
          'capturedForUid': currentUid,
        'capturedAtMs': now.millisecondsSinceEpoch,
      };
      await _persist(contextData);
      return contextData;
    }
  }

  /// Safely re-verifies an offline-pending referral against the server without
  /// creating retry loops (single-flight + cooldown guard).
  /// - If server confirms `valid: true`, upgrades state to `verified: true`.
  /// - If server rejects (`valid: false`) or throws a non-transient error
  ///   (`not-found`, `unimplemented`, `permission-denied`), clears the pending
  ///   referral so unverified data never lingers.
  /// - If a transient network error recurs, preserves `pendingVerification`.
  static Future<Map<String, dynamic>?> reverifyPendingReferralIfNeeded({
    bool force = false,
  }) async {
    final pending = await getPendingReferral();
    if (pending == null) return null;
    if (pending['verified'] == true) return pending;

    if (_inFlightReverify != null) return _inFlightReverify!;

    final now = DateTime.now();
    if (!force &&
        _lastReverifyAttemptAt != null &&
        now.difference(_lastReverifyAttemptAt!) < _reverifyCooldown) {
      return pending;
    }

    final code = normalizeCode((pending['referralCode'] ?? '').toString());
    if (!isValidReferralCodeFormat(code)) {
      await clearPendingReferral();
      return null;
    }

    _lastReverifyAttemptAt = now;
    final completer = Completer<Map<String, dynamic>?>();
    _inFlightReverify = completer.future;

    try {
      final resolver = resolverOverride ?? _defaultResolve;
      // Do not double-count link clicks on background re-verification.
      final data = await resolver(code, false);
      if (data == null || data['valid'] != true) {
        await clearPendingReferral();
        completer.complete(null);
        return null;
      }
      final canonicalCode = normalizeCode(
        (data['referralCode'] ?? code).toString(),
      );
      final updated = Map<String, dynamic>.from(pending)
        ..['referralCode'] = canonicalCode
        ..['representativeName'] =
            (data['representativeName'] ?? 'مندوب عقارات الانبار').toString()
        ..['verified'] = true
        ..['pendingVerification'] = false;
      await _persist(updated);
      completer.complete(updated);
      return updated;
    } catch (error) {
      if (!_isTransientNetworkError(error)) {
        await clearPendingReferral();
        completer.complete(null);
        return null;
      }
      completer.complete(pending);
      return pending;
    } finally {
      _inFlightReverify = null;
    }
  }

  /// Records confirmed owner attribution on the server once the owner submits
  /// an Office application or creates a Booking Venue (Chalet / Farm / Hall).
  /// Never calls `recordReferralAttribution` until server verification succeeds.
  static Future<bool> attachPendingReferralToActivity({
    required String activityType,
    required String activityId,
    String? applicationId,
  }) async {
    var pending = await getPendingReferral();
    if (pending == null) return false;
    if (pending['verified'] != true) {
      pending = await reverifyPendingReferralIfNeeded(force: true);
      if (pending == null || pending['verified'] != true) return false;
    }
    final code = normalizeCode((pending['referralCode'] ?? '').toString());
    if (!isValidReferralCodeFormat(code)) return false;
    try {
      final recorder = attributionOverride ?? _defaultRecordAttribution;
      await recorder({
        'referralCode': code,
        'activityType': activityType,
        'activityId': activityId,
        'applicationId': applicationId ?? activityId,
        'referralSource': pending['source'] ?? 'manual_code',
      });
      await clearPendingReferral();
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> clearPendingReferral() async {
    _cached = null;
    _lastCapturedCode = null;
    _lastCapturedAt = null;
    _lastReverifyAttemptAt = null;
    pendingReferralNotifier.value = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_prefsKey);
    } catch (_) {}
  }

  @visibleForTesting
  static void resetForTesting() {
    _cached = null;
    _lastCapturedCode = null;
    _lastCapturedAt = null;
    _inFlightReverify = null;
    _lastReverifyAttemptAt = null;
    pendingReferralNotifier.value = null;
    resolverOverride = null;
    attributionOverride = null;
    currentUidOverride = null;
  }
}

/// Reusable RTL banner shown inside onboarding forms (JoinOfficeScreen &
/// BookingVenueEditor). If a referral link/QR was captured, it displays a
/// read-only notice that the owner cannot overwrite. Otherwise it provides
/// an optional fallback field for entering a referral code after installation.
class ReferralAttributionBanner extends StatefulWidget {
  const ReferralAttributionBanner({super.key});

  @override
  State<ReferralAttributionBanner> createState() =>
      _ReferralAttributionBannerState();
}

class _ReferralAttributionBannerState extends State<ReferralAttributionBanner> {
  Map<String, dynamic>? _referral;
  bool _loading = true;
  bool _submitting = false;
  final _codeCtrl = TextEditingController();
  String? _error;

  @override
  void initState() {
    super.initState();
    ReferralContextService.pendingReferralNotifier.addListener(
      _onPendingChanged,
    );
    _load();
  }

  void _onPendingChanged() {
    if (!mounted) return;
    final latest = ReferralContextService.pendingReferralNotifier.value;
    setState(() {
      _referral = latest == null ? null : Map<String, dynamic>.from(latest);
      _loading = false;
    });
  }

  @override
  void dispose() {
    ReferralContextService.pendingReferralNotifier.removeListener(
      _onPendingChanged,
    );
    _codeCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final data = await ReferralContextService.getPendingReferral();
    if (mounted) {
      setState(() {
        _referral = data;
        _loading = false;
      });
    }
    if (data != null && data['verified'] != true) {
      final refreshed =
          await ReferralContextService.reverifyPendingReferralIfNeeded();
      if (mounted) {
        setState(() {
          _referral = refreshed;
        });
      }
    }
  }

  Future<void> _applyManualCode() async {
    final raw = _codeCtrl.text.trim();
    if (raw.isEmpty) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    final res = await ReferralContextService.captureReferralCode(
      raw,
      source: 'manual_code',
      trackClick: false,
    );
    if (!mounted) return;
    setState(() {
      _submitting = false;
      if (res != null) {
        _referral = res;
        _error = null;
      } else {
        _error = 'كود الإحالة غير صحيح أو غير مفعّل حالياً';
      }
    });
    if (res != null && res['verified'] == true) {
      ReferralStatusOverlay.show(
        payload: ReferralStatusPayload.success(
          referralCode: (res['referralCode'] ?? raw).toString(),
          representativeName: res['representativeName']?.toString(),
        ),
        context: context,
      );
    } else if (res != null) {
      ReferralStatusOverlay.show(
        payload: ReferralStatusPayload.pending(
          referralCode: (res['referralCode'] ?? raw).toString(),
        ),
        context: context,
      );
    } else {
      ReferralStatusOverlay.show(
        payload: ReferralStatusPayload.error(referralCode: raw),
        context: context,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const SizedBox.shrink();

    if (_referral != null) {
      final isVerified = _referral!['verified'] == true;
      final code = (_referral!['referralCode'] ?? '').toString();

      // Unverified offline-pending state: NEVER display a verified badge or
      // confirmed representative attribution until the server verifies it.
      if (!isVerified) {
        final p = RepPalette.of(context);
        return RepThemeScope(
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: RepCard(
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Icon(
                    Icons.hourglass_top_rounded,
                    color: p.textSecondary,
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'بانتظار التحقق من كود الإحالة عند توفر الاتصال',
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                            fontSize: 12.5,
                            color: p.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Text(
                              'كود الإحالة: ',
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 11.5,
                                color: p.textSecondary,
                              ),
                            ),
                            LtrTokenText(
                              code,
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: p.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }

      final repName = (_referral!['representativeName'] ?? 'مندوب معتمد')
          .toString();
      return RepThemeScope(
        child: Directionality(
          textDirection: TextDirection.rtl,
        child: Container(
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: RepBrandColors.navy,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: RepBrandColors.gold.withValues(alpha: 0.65),
            ),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.verified_outlined,
                color: RepBrandColors.gold,
                size: 22,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'تمت دعوتك عبر المندوب: $repName',
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: RepBrandColors.pearl,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        const Text(
                          'كود الإحالة المربوط بالطلب: ',
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 11.5,
                            color: Color(0xFFCBD5E1),
                          ),
                        ),
                        LtrTokenText(
                          code,
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: RepBrandColors.gold,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        ),
      );
    }

    final p = RepPalette.of(context);
    // Fallback optional manual referral code entry (adaptive Light & Dark mode)
    return RepThemeScope(
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: RepCard(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.badge_outlined, color: p.goldText, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'هل تمت دعوتك عن طريق مندوب؟ (اختياري)',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                      color: p.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'أنت كمالك النشاط تنشئ حسابك وتقدّم طلبك وتديره بنفسك. المندوب لا ينشئ الحساب ولا يقدّم الطلب نيابةً عنك.',
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 11.5,
                color: p.textSecondary,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: TextField(
                      controller: _codeCtrl,
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        color: p.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                      textCapitalization: TextCapitalization.characters,
                      decoration: p.inputDecoration(
                        label: 'كود الإحالة',
                        hint: 'R-XXXXX أو REP-XXXXXX',
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: RepBrandColors.navy,
                    foregroundColor: RepBrandColors.pearl,
                    minimumSize: const Size(88, 46),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: _submitting ? null : _applyManualCode,
                  child: _submitting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: RepBrandColors.gold,
                          ),
                        )
                      : const Text(
                          'تأكيد',
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                            color: RepBrandColors.gold,
                          ),
                        ),
                ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 6),
              Text(
                _error!,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: p.statusForeground(RepBrandColors.danger),
                ),
              ),
            ],
          ],
        ),
      ),
      ),
    );
  }
}
