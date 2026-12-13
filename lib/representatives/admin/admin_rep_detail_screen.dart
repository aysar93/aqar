import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/representative_models.dart';
import '../services/representative_export_service.dart';
import '../services/representative_service.dart';
import '../widgets/rep_ui_kit.dart';

/// Complete Professional Representative Profile Screen for Admin.
/// Displays personal & contact info (with Call/WhatsApp actions), short ID & QR,
/// full professional KPIs + conversion rate, profile/area editor, lifecycle
/// controls, statement PDF export, activity audit log, and commissions ledger.
class AdminRepDetailScreen extends StatefulWidget {
  final RepresentativeProfile rep;

  const AdminRepDetailScreen({super.key, required this.rep});

  @override
  State<AdminRepDetailScreen> createState() => _AdminRepDetailScreenState();
}

class _AdminRepDetailScreenState extends State<AdminRepDetailScreen> {
  final _service = RepresentativeService();
  bool _busy = false;

  Future<void> _callPhone(String phone) async {
    final clean = phone.replaceAll(RegExp(r'[^\d+]'), '');
    if (clean.isEmpty) return;
    final uri = Uri(scheme: 'tel', path: clean);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    }
  }

  Future<void> _openWhatsApp(String phone) async {
    var clean = phone.replaceAll(RegExp(r'[^\d]'), '');
    if (clean.startsWith('07') && clean.length == 11) {
      clean = '964${clean.substring(1)}';
    }
    if (clean.isEmpty) return;
    final uri = Uri.parse('https://wa.me/$clean');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _editProfileDialog(RepresentativeProfile rep) async {
    final p = RepPalette.of(context);
    final nameCtrl = TextEditingController(text: rep.displayName);
    final phoneCtrl = TextEditingController(text: rep.phone);
    final emailCtrl = TextEditingController(text: rep.email);
    final photoCtrl = TextEditingController(text: rep.photoUrl);
    final govCtrl = TextEditingController(text: rep.governorate);
    final primaryCtrl = TextEditingController(text: rep.primaryArea);
    final secondaryCtrl = TextEditingController(
      text: rep.secondaryAreas.join(', '),
    );
    final scopeCtrl = TextEditingController(text: rep.workScope);
    final targetCtrl = TextEditingController(text: '${rep.monthlyTarget}');
    final reasonCtrl = TextEditingController();

    final ok = await showRepDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: p.surface,
          title: Text(
            'تعديل ملف المندوب',
            style: TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
              color: p.textPrimary,
            ),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _field(nameCtrl, 'الاسم الكامل', p),
                const SizedBox(height: 8),
                _field(phoneCtrl, 'رقم الهاتف العراقي (مثال: 078...)', p),
                const SizedBox(height: 8),
                _field(emailCtrl, 'البريد الإلكتروني (اختياري)', p),
                const SizedBox(height: 8),
                _field(photoCtrl, 'رابط الصورة الشخصية (https://...)', p),
                const SizedBox(height: 8),
                _field(govCtrl, 'المحافظة', p),
                const SizedBox(height: 8),
                _field(primaryCtrl, 'المنطقة الأساسية', p),
                const SizedBox(height: 8),
                _field(secondaryCtrl, 'مناطق ثانوية (مفصولة بفاصلة)', p),
                const SizedBox(height: 8),
                _field(scopeCtrl, 'وصف نطاق العمل', p),
                const SizedBox(height: 8),
                _field(
                  targetCtrl,
                  'الهدف الشهري (أنشطة منشورة)',
                  p,
                  keyboardType: TextInputType.number,
                ),
                const SizedBox(height: 8),
                _field(reasonCtrl, 'سبب التعديل (يوثّق في سجل التدقيق)', p),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(
                'إلغاء',
                style: TextStyle(fontFamily: 'Cairo', color: p.textSecondary),
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: RepBrandColors.navy,
                foregroundColor: RepBrandColors.gold,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text(
                'حفظ التعديلات',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      final sec = secondaryCtrl.text
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      final pArea = primaryCtrl.text.trim();
      final allAreas = <String>{
        if (pArea.isNotEmpty) pArea,
        ...sec,
      }.toList();
      await _service.updateRepresentative(
        representativeId: rep.uid,
        displayName: nameCtrl.text.trim(),
        phone: phoneCtrl.text.trim(),
        email: emailCtrl.text.trim(),
        photoUrl: photoCtrl.text.trim(),
        governorate: govCtrl.text.trim(),
        primaryArea: pArea,
        secondaryAreas: sec,
        assignedAreas: allAreas,
        workScope: scopeCtrl.text.trim(),
        monthlyTarget: int.tryParse(targetCtrl.text.trim()),
        reason: reasonCtrl.text.trim().isEmpty
            ? 'تحديث بيانات ملف المندوب'
            : reasonCtrl.text.trim(),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'تم حفظ تعديلات ملف المندوب وتوثيقها في سجل التدقيق',
              style: TextStyle(fontFamily: 'Cairo'),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'تعذر حفظ التعديلات: $e',
              style: const TextStyle(fontFamily: 'Cairo'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(
    TextEditingController ctrl,
    String label,
    RepPalette p, {
    TextInputType? keyboardType,
  }) {
    return TextField(
      controller: ctrl,
      keyboardType: keyboardType,
      style: TextStyle(fontFamily: 'Cairo', color: p.textPrimary, fontSize: 13),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(
          fontFamily: 'Cairo',
          color: p.textSecondary,
          fontSize: 12,
        ),
        filled: true,
        fillColor: p.inputFill,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  Future<void> _changeStatus(String nextStatus, String title) async {
    final p = RepPalette.of(context);
    final reasonCtrl = TextEditingController();
    final ok = await showRepDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: p.surface,
          title: Text(
            title,
            style: TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
              color: p.textPrimary,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'جميع السجلات والعمولات التاريخية ستبقى محفوظة ولا تتأثر بهذا الإجراء.',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 12.5,
                  color: p.textSecondary,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: reasonCtrl,
                maxLines: 2,
                style: TextStyle(fontFamily: 'Cairo', color: p.textPrimary),
                decoration: InputDecoration(
                  labelText: 'السبب (يوثّق في سجل التدقيق)',
                  labelStyle: TextStyle(
                    fontFamily: 'Cairo',
                    color: p.textSecondary,
                  ),
                  filled: true,
                  fillColor: p.inputFill,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(
                'إلغاء',
                style: TextStyle(fontFamily: 'Cairo', color: p.textSecondary),
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: nextStatus == 'terminated'
                    ? RepBrandColors.danger
                    : RepBrandColors.navy,
                foregroundColor: RepBrandColors.pearl,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text(
                'تأكيد',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await _service.updateRepresentative(
        representativeId: widget.rep.uid,
        status: nextStatus,
        reason: reasonCtrl.text.trim(),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'تم تحديث حالة المندوب إلى: ${repStatusLabelAr(nextStatus)}',
              style: const TextStyle(fontFamily: 'Cairo'),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'تعذر التحديث: $e',
              style: const TextStyle(fontFamily: 'Cairo'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _infoRow(String label, String value, RepPalette p, {bool ltr = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 118,
            child: Text(
              label,
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 12.5,
                color: p.textSecondary,
              ),
            ),
          ),
          Expanded(
            child: ltr
                ? LtrTokenText(
                    value,
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: p.textPrimary,
                    ),
                  )
                : Text(
                    value,
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: p.textPrimary,
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = RepPalette.of(context);
    return RepThemeScope(
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: _service.streamRepresentative(widget.rep.uid),
          builder: (context, repSnap) {
            final rep = repSnap.data?.data() != null
                ? RepresentativeProfile.fromMap(
                    widget.rep.uid,
                    repSnap.data!.data()!,
                  )
                : widget.rep;

            final effectiveLink = rep.referralLink.isNotEmpty
                ? rep.referralLink
                : 'https://aysar93.github.io/aqar-pages/ref/?code=${rep.representativeCode}';

            return Scaffold(
              backgroundColor: p.scaffoldBg,
              appBar: AppBar(
                backgroundColor: RepBrandColors.navy,
                foregroundColor: RepBrandColors.pearl,
                title: Text(
                  'ملف المندوب — ${rep.displayName}',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 15.5,
                  ),
                ),
                actions: [
                  IconButton(
                    tooltip: 'تعديل الملف',
                    onPressed: _busy ? null : () => _editProfileDialog(rep),
                    icon: const Icon(Icons.edit_outlined),
                  ),
                ],
              ),
              body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: _service.streamCommissions(repId: rep.uid),
                builder: (context, commSnap) {
                  final comms = (commSnap.data?.docs ?? [])
                      .map(
                        (d) => RepresentativeCommission.fromMap(d.id, d.data()),
                      )
                      .toList();
                  final pendingSum = comms
                      .where(
                        (c) => ['Eligible', 'UnderReview'].contains(c.status),
                      )
                      .fold<int>(0, (s, c) => s + c.commissionAmount);
                  final approvedSum = comms
                      .where((c) => c.status == 'Approved')
                      .fold<int>(0, (s, c) => s + c.commissionAmount);
                  final paidSum = comms
                      .where((c) => c.status == 'Paid')
                      .fold<int>(0, (s, c) => s + c.commissionAmount);
                  final totalSum = pendingSum + approvedSum + paidSum;

                  return ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      // HERO CARD: Avatar + Name + Short ID + Status + QR + Quick Actions
                      RepHeroCard(
                        child: Column(
                          children: [
                            Row(
                              children: [
                                CircleAvatar(
                                  radius: 28,
                                  backgroundColor:
                                      RepBrandColors.gold.withValues(alpha: 0.22),
                                  backgroundImage: rep.photoUrl.isNotEmpty
                                      ? NetworkImage(rep.photoUrl)
                                      : null,
                                  child: rep.photoUrl.isEmpty
                                      ? Text(
                                          repInitials(rep.displayName),
                                          style: const TextStyle(
                                            fontFamily: 'Cairo',
                                            fontWeight: FontWeight.bold,
                                            fontSize: 18,
                                            color: RepBrandColors.goldLight,
                                          ),
                                        )
                                      : null,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        rep.displayName,
                                        style: const TextStyle(
                                          fontFamily: 'Cairo',
                                          fontSize: 17,
                                          fontWeight: FontWeight.bold,
                                          color: RepBrandColors.pearl,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      LtrTokenText(
                                        rep.effectiveShortId,
                                        style: const TextStyle(
                                          fontFamily: 'Cairo',
                                          fontSize: 14,
                                          fontWeight: FontWeight.bold,
                                          color: RepBrandColors.goldLight,
                                          letterSpacing: 1.1,
                                        ),
                                      ),
                                      LtrTokenText(
                                        'UID: ${rep.uid}',
                                        style: const TextStyle(
                                          fontFamily: 'Cairo',
                                          fontSize: 10.5,
                                          color: Color(0xFF94A3B8),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                RepStatusBadge(
                                  label: repStatusLabelAr(rep.status),
                                  color: repStatusColor(rep.status),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: QrImageView(
                                data: effectiveLink,
                                size: 144,
                                backgroundColor: Colors.white,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              alignment: WrapAlignment.center,
                              children: [
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: RepBrandColors.gold,
                                    foregroundColor: RepBrandColors.navy,
                                  ),
                                  icon: const Icon(Icons.copy_rounded, size: 16),
                                  label: const Text(
                                    'نسخ الكود',
                                    style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  onPressed: () {
                                    Clipboard.setData(
                                      ClipboardData(
                                        text: rep.representativeCode,
                                      ),
                                    );
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'تم نسخ كود المندوب',
                                          style: TextStyle(fontFamily: 'Cairo'),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: RepBrandColors.pearl,
                                    side: const BorderSide(
                                      color: RepBrandColors.gold,
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.share_outlined,
                                    size: 16,
                                  ),
                                  label: const Text(
                                    'مشاركة الرابط',
                                    style: TextStyle(fontFamily: 'Cairo'),
                                  ),
                                  onPressed: () => Share.share(
                                    'دعوة رسمية لعقارات الانبار\nالمندوب: ${rep.displayName}\nالكود: ${rep.representativeCode}\n$effectiveLink',
                                  ),
                                ),
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: RepBrandColors.pearl,
                                    side: const BorderSide(
                                      color: Color(0x66C5A16B),
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.picture_as_pdf_outlined,
                                    size: 16,
                                    color: RepBrandColors.goldLight,
                                  ),
                                  label: const Text(
                                    'كشف PDF',
                                    style: TextStyle(fontFamily: 'Cairo'),
                                  ),
                                  onPressed: () =>
                                      RepresentativeExportService.exportArabicPdf(
                                        context: context,
                                        fileName:
                                            'rep_${rep.representativeCode}.pdf',
                                        reportTitle:
                                            'كشف حساب المندوب ${rep.displayName}',
                                        subtitle:
                                            'المعرف: ${rep.effectiveShortId} • الهاتف: ${rep.phone.isEmpty ? "غير متوفر" : rep.phone}',
                                        summaryMetrics: {
                                          'إجمالي العمولات': formatIqd(totalSum),
                                          'المعلق': formatIqd(pendingSum),
                                          'المعتمد': formatIqd(approvedSum),
                                          'المصروف': formatIqd(paidSum),
                                        },
                                        headers: const [
                                          'النشاط',
                                          'النوع',
                                          'المبلغ',
                                          'الحالة',
                                        ],
                                        rows: comms
                                            .map(
                                              (c) => [
                                                c.activityName,
                                                activityTypeLabelAr(
                                                  c.activityType,
                                                ),
                                                formatIqd(c.commissionAmount),
                                                commissionStatusLabelAr(
                                                  c.status,
                                                ),
                                              ],
                                            )
                                            .toList(),
                                      ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),

                      // DIRECT COMMUNICATION + PERSONAL INFO CARD
                      RepCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'البيانات الشخصية والتواصل',
                                    style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14.5,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                ),
                                TextButton.icon(
                                  onPressed: _busy
                                      ? null
                                      : () => _editProfileDialog(rep),
                                  icon: const Icon(Icons.edit_outlined, size: 16),
                                  label: const Text(
                                    'تعديل',
                                    style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const Divider(height: 14),
                            _infoRow('المعرف المختصر', rep.effectiveShortId, p, ltr: true),
                            _infoRow('كود الإحالة', rep.representativeCode, p, ltr: true),
                            if (rep.phone.isNotEmpty)
                              _infoRow('رقم الهاتف', rep.phone, p, ltr: true),
                            if (rep.email.isNotEmpty)
                              _infoRow('البريد الإلكتروني', rep.email, p, ltr: true),
                            _infoRow(
                              'تاريخ الانضمام',
                              formatRepDate(rep.startedAt),
                              p,
                            ),
                            _infoRow('المحافظة', rep.governorate, p),
                            _infoRow(
                              'المنطقة الأساسية',
                              rep.primaryArea.isEmpty
                                  ? 'غير مسندة'
                                  : rep.primaryArea,
                              p,
                            ),
                            if (rep.secondaryAreas.isNotEmpty)
                              _infoRow(
                                'مناطق ثانوية',
                                rep.secondaryAreas.join('، '),
                                p,
                              ),
                            if (rep.workScope.isNotEmpty)
                              _infoRow('نطاق العمل', rep.workScope, p),
                            if (rep.phone.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: RepBrandColors.navy,
                                      foregroundColor: RepBrandColors.gold,
                                    ),
                                    icon: const Icon(Icons.call_outlined, size: 16),
                                    label: const Text(
                                      'اتصال هاتفي',
                                      style: TextStyle(
                                        fontFamily: 'Cairo',
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    onPressed: () => _callPhone(rep.phone),
                                  ),
                                  OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor:
                                          p.statusForeground(RepBrandColors.success),
                                      side: const BorderSide(
                                        color: RepBrandColors.success,
                                      ),
                                    ),
                                    icon: const Icon(Icons.chat_outlined, size: 16),
                                    label: const Text(
                                      'واتساب',
                                      style: TextStyle(
                                        fontFamily: 'Cairo',
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    onPressed: () => _openWhatsApp(rep.phone),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),

                      // PROFESSIONAL KPIs GRID (2-column, 1.25 aspect ratio -> ZERO overflow!)
                      const RepSectionHeader(
                        title: 'مؤشرات الأداء والعمولات',
                        subtitle: 'إحصائيات فورية مرتبطة بسجلات المندوب الفعلية.',
                      ),
                      GridView.count(
                        crossAxisCount: 2,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        mainAxisSpacing: 10,
                        crossAxisSpacing: 10,
                        childAspectRatio: 1.25,
                        children: [
                          RepKpiTile(
                            label: 'الأنشطة المنشورة',
                            value: '${rep.publishedCount}/${rep.monthlyTarget}',
                            caption:
                                'نسبة التحويل: ${rep.conversionRate.toStringAsFixed(0)}%',
                            icon: Icons.verified_outlined,
                            accent: RepBrandColors.info,
                          ),
                          RepKpiTile(
                            label: 'العملاء والزيارات',
                            value: '${rep.leadsCount} عميل',
                            caption:
                                'الزيارات: ${rep.visitsCount} • الإحالات: ${rep.referralSignups}',
                            icon: Icons.people_outline_rounded,
                            accent: RepBrandColors.gold,
                          ),
                          RepKpiTile(
                            label: 'إجمالي العمولات',
                            value: formatIqd(totalSum),
                            caption: 'معلق: ${formatIqd(pendingSum)}',
                            icon: Icons.account_balance_wallet_outlined,
                            accent: RepBrandColors.warning,
                          ),
                          RepKpiTile(
                            label: 'العمولات المصروفة',
                            value: formatIqd(paidSum),
                            caption: 'معتمد: ${formatIqd(approvedSum)}',
                            icon: Icons.payments_outlined,
                            accent: RepBrandColors.success,
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      // LIFECYCLE CONTROLS
                      RepCard(
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          alignment: WrapAlignment.center,
                          children: [
                            if (rep.status != 'active')
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: RepBrandColors.success,
                                  foregroundColor: Colors.white,
                                ),
                                onPressed: _busy
                                    ? null
                                    : () => _changeStatus(
                                        'active',
                                        'إعادة تفعيل المندوب',
                                      ),
                                icon: const Icon(
                                  Icons.play_circle_outline,
                                  size: 18,
                                ),
                                label: const Text(
                                  'إعادة تفعيل',
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            if (rep.status == 'active')
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor:
                                      p.statusForeground(RepBrandColors.warning),
                                  side: const BorderSide(
                                    color: RepBrandColors.warning,
                                  ),
                                ),
                                onPressed: _busy
                                    ? null
                                    : () => _changeStatus(
                                        'suspended',
                                        'إيقاف المندوب مؤقتاً',
                                      ),
                                icon: const Icon(
                                  Icons.pause_circle_outline,
                                  size: 18,
                                ),
                                label: const Text(
                                  'إيقاف مؤقت',
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            if (rep.status != 'terminated')
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor:
                                      p.statusForeground(RepBrandColors.danger),
                                  side: const BorderSide(
                                    color: RepBrandColors.danger,
                                  ),
                                ),
                                onPressed: _busy
                                    ? null
                                    : () => _changeStatus(
                                        'terminated',
                                        'إنهاء صفة المندوب',
                                      ),
                                icon: const Icon(
                                  Icons.person_off_outlined,
                                  size: 18,
                                ),
                                label: const Text(
                                  'إنهاء الصفة',
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // COMMISSIONS LEDGER
                      const RepSectionHeader(
                        title: 'سجل عمولات المندوب',
                        subtitle: 'جميع العمولات الصادرة عن أنشطة هذا المندوب.',
                      ),
                      if (comms.isEmpty)
                        const RepEmptyState(
                          icon: Icons.receipt_long_outlined,
                          title: 'لا توجد عمولات مسجلة',
                          description:
                              'تُصدر العمولات تلقائياً عند موافقة الإدارة ونشر النشاط فعلياً.',
                        )
                      else
                        ...comms.map(
                          (c) => RepCard(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.all(12),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        c.activityName,
                                        style: TextStyle(
                                          fontFamily: 'Cairo',
                                          fontWeight: FontWeight.bold,
                                          color: p.textPrimary,
                                        ),
                                      ),
                                      Text(
                                        '${activityTypeLabelAr(c.activityType)} • ${formatRepDate(c.eligibleAt)} • تعرفة v${c.commissionRateVersion}',
                                        style: TextStyle(
                                          fontFamily: 'Cairo',
                                          fontSize: 11.5,
                                          color: p.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      formatIqd(c.commissionAmount),
                                      style: TextStyle(
                                        fontFamily: 'Cairo',
                                        fontWeight: FontWeight.bold,
                                        color: p.goldText,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    RepStatusBadge(
                                      label: commissionStatusLabelAr(c.status),
                                      color: commissionStatusColor(c.status),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      const SizedBox(height: 16),

                      // REP ACTIVITY AUDIT LOG
                      const RepSectionHeader(
                        title: 'سجل نشاط المندوب والتعديلات',
                        subtitle: 'أحدث العمليات الإدارية المرتبطة بهذا المندوب.',
                      ),
                      StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                        stream: _service.streamAuditLogs(limit: 40),
                        builder: (context, auditSnap) {
                          final logs = (auditSnap.data?.docs ?? []).where((d) {
                            final m = d.data();
                            return m['entityId'] == rep.uid ||
                                m['actorUid'] == rep.uid;
                          }).take(10).toList();
                          if (logs.isEmpty) {
                            return const RepEmptyState(
                              icon: Icons.history_rounded,
                              title: 'لا توجد سجلات نشاط بعد',
                              description:
                                  'ستظهر هنا التعديلات الإدارية وحركات التوزيع والعمولات الخاصة بالمندوب.',
                            );
                          }
                          return Column(
                            children: logs.map((d) {
                              final m = d.data();
                              final dt = parseRepDate(
                                m['timestampMs'] ?? m['createdAt'],
                              );
                              return RepCard(
                                margin: const EdgeInsets.only(bottom: 8),
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: LtrTokenText(
                                            (m['action'] ?? 'event').toString(),
                                            style: TextStyle(
                                              fontFamily: 'Cairo',
                                              fontWeight: FontWeight.bold,
                                              fontSize: 12,
                                              color: p.textPrimary,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          formatRepDate(dt),
                                          style: TextStyle(
                                            fontFamily: 'Cairo',
                                            fontSize: 11,
                                            color: p.textMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                    if ((m['reason'] ?? '')
                                        .toString()
                                        .isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 4),
                                        child: Text(
                                          m['reason'].toString(),
                                          style: TextStyle(
                                            fontFamily: 'Cairo',
                                            fontSize: 12,
                                            color: p.textSecondary,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              );
                            }).toList(),
                          );
                        },
                      ),
                    ],
                  );
                },
              ),
            );
          },
        ),
      ),
    );
  }
}
