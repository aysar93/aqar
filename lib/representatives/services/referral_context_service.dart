import 'dart:convert';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/representative_models.dart';
import '../widgets/rep_ui_kit.dart';

/// Persists an incoming referral code across app navigation, login, and restarts
/// so that an owner opening a referral link or entering a code never loses
/// attribution during onboarding (Office, Chalet, Farm, or Hall).
class ReferralContextService {
  static const _prefsKey = 'aqar_pending_referral_context_v1';
  static Map<String, dynamic>? _cached;

  static Future<Map<String, dynamic>?> getPendingReferral() async {
    if (_cached != null) return Map<String, dynamic>.from(_cached!);
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic> &&
          (decoded['referralCode'] ?? '').toString().isNotEmpty) {
        _cached = decoded;
        return Map<String, dynamic>.from(decoded);
      }
    } catch (_) {}
    return null;
  }

  /// Captures & validates a referral code via server (`resolveReferralCode`)
  /// and saves it persistently. Once locked via deep link/QR, the owner cannot
  /// silently alter the attributed representative from the UI.
  static Future<Map<String, dynamic>?> captureReferralCode(
    String rawCode, {
    String source = 'deep_link',
    bool trackClick = true,
  }) async {
    final code = rawCode.trim().toUpperCase();
    if (!RegExp(r'^REP-[A-Z0-9]{4,12}$').hasMatch(code)) return null;
    try {
      final res = await FirebaseFunctions.instance
          .httpsCallable('resolveReferralCode')
          .call({'referralCode': code, 'trackClick': trackClick});
      final data = Map<String, dynamic>.from(res.data as Map);
      if (data['valid'] != true) return null;
      final contextData = <String, dynamic>{
        'referralCode': data['referralCode'].toString(),
        'representativeName':
            (data['representativeName'] ?? 'مندوب عقارات الانبار').toString(),
        'source': source,
        'locked': source == 'deep_link' || source == 'qr_code',
        'capturedAtMs': DateTime.now().millisecondsSinceEpoch,
      };
      _cached = contextData;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, jsonEncode(contextData));
      return contextData;
    } catch (_) {
      return null;
    }
  }

  /// Records confirmed owner attribution on the server once the owner submits
  /// an Office application or creates a Booking Venue (Chalet / Farm / Hall).
  static Future<bool> attachPendingReferralToActivity({
    required String activityType,
    required String activityId,
    String? applicationId,
  }) async {
    final pending = await getPendingReferral();
    if (pending == null) return false;
    final code = (pending['referralCode'] ?? '').toString();
    if (code.isEmpty) return false;
    try {
      await FirebaseFunctions.instance
          .httpsCallable('recordReferralAttribution')
          .call({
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
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_prefsKey);
    } catch (_) {}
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
    _load();
  }

  @override
  void dispose() {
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
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const SizedBox.shrink();

    if (_referral != null) {
      final repName = (_referral!['representativeName'] ?? 'مندوب معتمد')
          .toString();
      final code = (_referral!['referralCode'] ?? '').toString();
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
                        hint: 'REP-XXXXXX',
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
