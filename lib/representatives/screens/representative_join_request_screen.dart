import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../campaigns/services/campaign_service.dart';
import '../models/representative_models.dart';
import '../widgets/rep_ui_kit.dart';

/// User-facing application form for joining Aqar Al-Anbar as a Representative.
/// Writes strictly to `representative_applications/{uid}` with `status: 'pending'`
/// so Admins can review and approve via the existing `promoteUserToRepresentative`
/// Cloud Function inside AdminRepresentativesDashboard -> طلبات الانضمام.
class RepresentativeJoinRequestScreen extends StatefulWidget {
  const RepresentativeJoinRequestScreen({
    super.key,
    this.sourceCampaignId,
  });

  final String? sourceCampaignId;

  @override
  State<RepresentativeJoinRequestScreen> createState() =>
      _RepresentativeJoinRequestScreenState();
}

class _RepresentativeJoinRequestScreenState
    extends State<RepresentativeJoinRequestScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _cityCtrl = TextEditingController(text: 'الرمادي');
  final _experienceCtrl = TextEditingController();

  bool _submitting = false;

  static const List<String> _anbarCities = [
    'الرمادي',
    'الفلوجة',
    'هيت',
    'حديثة',
    'عانة',
    'راوة',
    'القائم',
    'الرطبة',
    'الكرمة',
    'الصقلاوية',
    'الخالدية',
    'الحبانية',
  ];

  @override
  void initState() {
    super.initState();
    _prefillFromProfile();
  }

  Future<void> _prefillFromProfile() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();
      final data = doc.data();
      if (!mounted || data == null) return;
      if (_nameCtrl.text.trim().isEmpty) {
        _nameCtrl.text =
            (data['name'] ?? data['displayName'] ?? user.displayName ?? '')
                .toString();
      }
      if (_phoneCtrl.text.trim().isEmpty) {
        _phoneCtrl.text =
            (data['phone'] ?? data['phoneNumber'] ?? user.phoneNumber ?? '')
                .toString();
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _cityCtrl.dispose();
    _experienceCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'يرجى تسجيل الدخول أولاً لتقديم طلب الانضمام كمندوب.',
            style: TextStyle(fontFamily: 'Cairo'),
          ),
        ),
      );
      return;
    }
    if (!_formKey.currentState!.validate()) return;

    setState(() => _submitting = true);
    try {
      await FirebaseFirestore.instance
          .collection('representative_applications')
          .doc(user.uid)
          .set({
        'uid': user.uid,
        'fullName': _nameCtrl.text.trim(),
        'phone': _phoneCtrl.text.trim(),
        'city': _cityCtrl.text.trim(),
        'experienceNotes': _experienceCtrl.text.trim(),
        'status': 'pending',
        if (widget.sourceCampaignId != null &&
            widget.sourceCampaignId!.trim().isNotEmpty)
          'sourceCampaignId': widget.sourceCampaignId!.trim(),
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      if (widget.sourceCampaignId != null &&
          widget.sourceCampaignId!.trim().isNotEmpty) {
        await CampaignService().recordSubmission(widget.sourceCampaignId!);
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFF16A34A),
          content: Text(
            'تم إرسال طلب الانضمام كمندوب بنجاح وسيتم مراجعته من الإدارة.',
            style: TextStyle(fontFamily: 'Cairo'),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFFDC2626),
          content: Text(
            'تعذّر إرسال الطلب حالياً: $e',
            style: const TextStyle(fontFamily: 'Cairo'),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    final p = RepPalette.of(context);

    return RepThemeScope(
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor: p.scaffoldBg,
          appBar: AppBar(
            backgroundColor: RepBrandColors.navy,
            foregroundColor: Colors.white,
            title: const Text(
              'انضم إلينا كمندوب عقاري',
              style: TextStyle(
                fontFamily: 'Cairo',
                fontWeight: FontWeight.w800,
                fontSize: 17,
              ),
            ),
          ),
          body: user == null
              ? _buildGuestNotice(p)
              : StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                  stream: FirebaseFirestore.instance
                      .collection('users')
                      .doc(user.uid)
                      .snapshots(),
                  builder: (context, userSnap) {
                    if (userSnap.connectionState == ConnectionState.waiting &&
                        !userSnap.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final userData = userSnap.data?.data();
                    if (userData != null &&
                        userData['isRepresentative'] == true) {
                      return _buildExistingStatusView(
                        p,
                        {
                          'fullName': userData['name'] ?? '',
                          'city': userData['city'] ?? '',
                        },
                        'approved',
                      );
                    }
                    return StreamBuilder<
                        DocumentSnapshot<Map<String, dynamic>>>(
                      stream: FirebaseFirestore.instance
                          .collection('representative_applications')
                          .doc(user.uid)
                          .snapshots(),
                      builder: (context, snap) {
                        if (snap.connectionState == ConnectionState.waiting &&
                            !snap.hasData) {
                          return const Center(
                              child: CircularProgressIndicator());
                        }
                        if (snap.hasError) {
                          return Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(
                                'تعذر التحقق من حالة طلبك حالياً. تحقق من الاتصال وحاول مرة أخرى.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.w700,
                                  color: p.textSecondary,
                                ),
                              ),
                            ),
                          );
                        }
                        final existing = snap.data?.data();
                        if (existing != null) {
                          final status =
                              (existing['status'] ?? 'pending').toString();
                          if (status == 'pending' || status == 'approved') {
                            return _buildExistingStatusView(
                                p, existing, status);
                          }
                        }
                        return _buildFormBody(p, existing);
                      },
                    );
                  },
                ),
        ),
      ),
    );
  }

  Widget _buildGuestNotice(RepPalette p) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: RepCard(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.badge_rounded,
                size: 56,
                color: RepBrandColors.gold,
              ),
              const SizedBox(height: 14),
              Text(
                'سجّل دخولك أولاً',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'لتقديم طلب الانضمام كمندوب رسمي في منصة عقارات الانبار، يرجى تسجيل الدخول بحسابك أولاً.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 13.5,
                  color: p.textSecondary,
                  height: 1.6,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildExistingStatusView(
    RepPalette p,
    Map<String, dynamic> data,
    String status,
  ) {
    final isApproved = status == 'approved';
    final badgeColor =
        isApproved ? const Color(0xFF16A34A) : RepBrandColors.gold;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        RepCard(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              CircleAvatar(
                radius: 34,
                backgroundColor: badgeColor.withValues(alpha: 0.16),
                child: Icon(
                  isApproved
                      ? Icons.verified_rounded
                      : Icons.hourglass_top_rounded,
                  size: 36,
                  color: badgeColor,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                isApproved
                    ? 'تمت الموافقة على انضمامك كمندوب!'
                    : 'طلبك قيد المراجعة الإدارية',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                isApproved
                    ? 'يمكنك الآن الوصول إلى لوحة المندوب والبدء بمشاركة رابط الإحالة الخاص بك.'
                    : 'استلمت إدارة عقارات الانبار طلبك بنجاح، وسيتم إشعارك فور مراجعته والموافقة عليه.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 13.5,
                  color: p.textSecondary,
                  height: 1.6,
                ),
              ),
              const SizedBox(height: 18),
              _summaryRow(p, 'الاسم', (data['fullName'] ?? '').toString()),
              _summaryRow(p, 'الهاتف', (data['phone'] ?? '').toString()),
              _summaryRow(p, 'المنطقة', (data['city'] ?? '').toString()),
            ],
          ),
        ),
      ],
    );
  }

  Widget _summaryRow(RepPalette p, String label, String value) {
    if (value.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 13,
              color: p.textSecondary,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: p.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFormBody(RepPalette p, Map<String, dynamic>? previousRejected) {
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: const LinearGradient(
              colors: [RepBrandColors.navy, Color(0xFF1E293B)],
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
            ),
            border: Border.all(
              color: RepBrandColors.gold.withValues(alpha: 0.4),
            ),
          ),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.workspace_premium_rounded,
                      color: RepBrandColors.gold, size: 24),
                  SizedBox(width: 8),
                  Text(
                    'برنامج مندوبي عقارات الانبار',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
              SizedBox(height: 8),
              Text(
                'انضم إلى فريق المندوبين المعتمدين، ساعد المكاتب العقارية وأصحاب الشاليهات والمزارع والقاعات في الانضمام، واحصل على عمولات موثّقة وشفافة.',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 13,
                  color: Color(0xFFE2E8F0),
                  height: 1.6,
                ),
              ),
            ],
          ),
        ),
        if (previousRejected != null &&
            previousRejected['status'] == 'rejected') ...[
          const SizedBox(height: 14),
          RepCard(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                const Icon(Icons.info_outline_rounded,
                    color: Color(0xFFDC2626)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'تم رفض طلبك السابق${(previousRejected['rejectionReason'] ?? '').toString().trim().isNotEmpty ? ': ${previousRejected['rejectionReason']}' : ''}. يمكنك تحديث بياناتك وإعادة التقديم.',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 12.5,
                      color: p.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        RepCard(
          padding: const EdgeInsets.all(18),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _nameCtrl,
                  maxLength: 120,
                  decoration: const InputDecoration(
                    labelText: 'الاسم الكامل',
                    prefixIcon: Icon(Icons.person_outline_rounded),
                    counterText: '',
                  ),
                  validator: (v) {
                    final s = (v ?? '').trim();
                    if (s.length < 3) return 'يرجى إدخال الاسم الكامل';
                    if (s.length > 120) return 'الاسم طويل جداً (الحد الأقصى 120 حرفاً)';
                    return null;
                  },
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _phoneCtrl,
                  keyboardType: TextInputType.phone,
                  maxLength: 30,
                  decoration: const InputDecoration(
                    labelText: 'رقم الهاتف (واتساب)',
                    prefixIcon: Icon(Icons.phone_outlined),
                    counterText: '',
                  ),
                  validator: (v) {
                    final digits =
                        (v ?? '').replaceAll(RegExp(r'[^0-9]'), '');
                    return digits.length < 10
                        ? 'يرجى إدخال رقم هاتف صحيح'
                        : null;
                  },
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: _anbarCities.contains(_cityCtrl.text)
                      ? _cityCtrl.text
                      : _anbarCities.first,
                  decoration: const InputDecoration(
                    labelText: 'المدينة / منطقة العمل في الأنبار',
                    prefixIcon: Icon(Icons.location_on_outlined),
                  ),
                  items: _anbarCities
                      .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                      .toList(),
                  onChanged: (val) {
                    if (val != null) _cityCtrl.text = val;
                  },
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _experienceCtrl,
                  maxLines: 3,
                  maxLength: 2000,
                  decoration: const InputDecoration(
                    labelText: 'الخبرة أو نبذة مختصرة (اختياري)',
                    prefixIcon: Icon(Icons.notes_rounded),
                  ),
                ),
                const SizedBox(height: 20),
                ElevatedButton.icon(
                  onPressed: _submitting ? null : _submit,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: RepBrandColors.gold,
                    foregroundColor: RepBrandColors.navy,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: _submitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send_rounded),
                  label: Text(
                    _submitting ? 'جارٍ إرسال الطلب...' : 'إرسال طلب الانضمام',
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
