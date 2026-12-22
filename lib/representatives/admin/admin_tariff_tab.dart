import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../models/representative_models.dart';
import '../services/representative_service.dart';
import '../widgets/rep_ui_kit.dart';

/// Dedicated Admin Tab: Commission Tariff Management ("إعدادات العمولات والتعرفة").
/// Allows authorized Admin to view, edit, enable/disable per activity type,
/// schedule effective start date, preview impact, confirm save, and inspect
/// immutable historical tariff versions.
class AdminTariffTab extends StatefulWidget {
  final RepresentativeService service;

  const AdminTariffTab({super.key, required this.service});

  @override
  State<AdminTariffTab> createState() => _AdminTariffTabState();
}

class _AdminTariffTabState extends State<AdminTariffTab> {
  final _officeCtrl = TextEditingController();
  final _chaletCtrl = TextEditingController();
  final _farmCtrl = TextEditingController();
  final _hallCtrl = TextEditingController();
  final _reasonCtrl = TextEditingController();

  bool _initialized = false;
  bool _saving = false;
  DateTime? _effectiveDate;
  final Map<String, bool> _enabled = {
    'office': true,
    'chalet': true,
    'farm': true,
    'hall': true,
  };

  @override
  void dispose() {
    _officeCtrl.dispose();
    _chaletCtrl.dispose();
    _farmCtrl.dispose();
    _hallCtrl.dispose();
    _reasonCtrl.dispose();
    super.dispose();
  }

  void _syncFromDoc(Map<String, dynamic> data) {
    if (_initialized) return;
    final rates = data['commissionRates'] is Map
        ? Map<String, dynamic>.from(data['commissionRates'] as Map)
        : const <String, dynamic>{};
    final enabledMap = data['enabledTypes'] is Map
        ? Map<String, dynamic>.from(data['enabledTypes'] as Map)
        : const <String, dynamic>{};
    _officeCtrl.text = '${rates['office'] ?? 5000}';
    _chaletCtrl.text = '${rates['chalet'] ?? 7500}';
    _farmCtrl.text = '${rates['farm'] ?? 7500}';
    _hallCtrl.text = '${rates['hall'] ?? 10000}';
    for (final k in _enabled.keys) {
      _enabled[k] = enabledMap[k] != false;
    }
    _initialized = true;
  }

  Future<void> _previewAndSave(Map<String, dynamic> currentData) async {
    final p = RepPalette.of(context);
    final office = int.tryParse(_officeCtrl.text.trim());
    final chalet = int.tryParse(_chaletCtrl.text.trim());
    final farm = int.tryParse(_farmCtrl.text.trim());
    final hall = int.tryParse(_hallCtrl.text.trim());

    if (office == null ||
        chalet == null ||
        farm == null ||
        hall == null ||
        office <= 0 ||
        chalet <= 0 ||
        farm <= 0 ||
        hall <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'يرجى إدخال مبالغ صحيحة موجبة لجميع الأنشطة الأربعة.',
            style: TextStyle(fontFamily: 'Cairo'),
          ),
        ),
      );
      return;
    }

    final reason = _reasonCtrl.text.trim();
    if (reason.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'يرجى كتابة سبب تعديل التعرفة للتوثيق في سجل التدقيق.',
            style: TextStyle(fontFamily: 'Cairo'),
          ),
        ),
      );
      return;
    }

    final prevRates = currentData['commissionRates'] is Map
        ? Map<String, dynamic>.from(currentData['commissionRates'] as Map)
        : const <String, dynamic>{
            'office': 5000,
            'chalet': 7500,
            'farm': 7500,
            'hall': 10000,
          };
    final prevVer = (currentData['rateVersion'] is num)
        ? (currentData['rateVersion'] as num).toInt()
        : 1;

    final confirmed = await showRepDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: p.surface,
          title: Text(
            'معاينة أثر تعديل التعرفة (إصدار v${prevVer + 1})',
            style: TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
              color: p.textPrimary,
            ),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '• لا تتأثر أي عمولات سابقة أو معتمدة أو مصروفة.\n'
                  '• يُطبّق الإصدار الجديد على الأنشطة المنشورة بعد تاريخ السريان فقط.',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12,
                    color: p.textSecondary,
                  ),
                ),
                const SizedBox(height: 10),
                _diffLine('مكتب عقاري', prevRates['office'], office, _enabled['office']!, p),
                _diffLine('شاليه', prevRates['chalet'], chalet, _enabled['chalet']!, p),
                _diffLine('مزرعة', prevRates['farm'], farm, _enabled['farm']!, p),
                _diffLine('قاعة مناسبات', prevRates['hall'], hall, _enabled['hall']!, p),
                const SizedBox(height: 8),
                Text(
                  'تاريخ السريان: ${_effectiveDate == null ? "فوراً" : formatRepDate(_effectiveDate)}',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: p.goldText,
                  ),
                ),
                Text(
                  'السبب: $reason',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12,
                    color: p.textSecondary,
                  ),
                ),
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
                'اعتماد وحفظ التعرفة',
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
    if (confirmed != true) return;

    setState(() => _saving = true);
    try {
      await widget.service.updateSettings({
        'commissionRates': {
          'office': office,
          'chalet': chalet,
          'farm': farm,
          'hall': hall,
        },
        'enabledTypes': Map<String, bool>.from(_enabled),
        if (_effectiveDate != null)
          'effectiveFromMs': _effectiveDate!.millisecondsSinceEpoch,
        'reason': reason,
      });
      _reasonCtrl.clear();
      _effectiveDate = null;
      _initialized = false;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'تم حفظ التعرفة الجديدة وتوثيق الإصدار في سجل التدقيق',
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
              'تعذر حفظ التعرفة: $e',
              style: const TextStyle(fontFamily: 'Cairo'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _diffLine(String label, dynamic oldVal, int newVal, bool active, RepPalette p) {
    final oldNum = (oldVal is num) ? oldVal.toInt() : newVal;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Text(
        '$label: ${formatIqd(oldNum)} ← ${formatIqd(newVal)} (${active ? "مفعّل" : "موقوف"})',
        style: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 12.5,
          color: p.textPrimary,
        ),
      ),
    );
  }

  Widget _rateRow(
    String typeKey,
    String title,
    IconData icon,
    TextEditingController ctrl,
    RepPalette p,
  ) {
    final isOn = _enabled[typeKey] ?? true;
    return RepCard(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          Row(
            children: [
              Icon(icon, color: p.goldText, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: p.textPrimary,
                  ),
                ),
              ),
              Switch(
                value: isOn,
                activeThumbColor: RepBrandColors.gold,
                onChanged: (v) => setState(() => _enabled[typeKey] = v),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: ctrl,
            enabled: isOn,
            keyboardType: TextInputType.number,
            style: TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
              color: p.textPrimary,
            ),
            decoration: InputDecoration(
              labelText: 'قيمة العمولة (دينار عراقي)',
              labelStyle: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 12,
                color: p.textSecondary,
              ),
              suffixText: 'د.ع',
              filled: true,
              fillColor: p.inputFill,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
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
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: widget.service.streamSettings(),
      builder: (context, snap) {
        if (snap.hasError) {
          return RepErrorState(
            message: 'تعذر تحميل إعدادات التعرفة: ${snap.error}',
            onRetry: () => setState(() => _initialized = false),
          );
        }
        if (snap.connectionState == ConnectionState.waiting && !snap.hasData) {
          return const RepLoadingState(label: 'جارٍ تحميل التعرفة المعتمدة...');
        }
        final data = snap.data?.data() ?? const <String, dynamic>{};
        _syncFromDoc(data);
        final version = (data['rateVersion'] is num)
            ? (data['rateVersion'] as num).toInt()
            : 1;
        final pendingTariff = data['pendingTariff'] is Map
            ? Map<String, dynamic>.from(data['pendingTariff'] as Map)
            : null;
        final history = (data['tariffHistory'] is List)
            ? (data['tariffHistory'] as List)
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList()
            : const <Map<String, dynamic>>[];

        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            RepHeroCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'إعدادات العمولات والتعرفة',
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: RepBrandColors.pearl,
                          ),
                        ),
                      ),
                      RepStatusBadge(
                        label: 'الإصدار v$version',
                        color: RepBrandColors.gold,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'التعرفة المحددة هنا تُحسب حصرياً في الخادم عند نشر النشاط فعلياً. أي تعديل يُحفظ كإصدار جديد ولا يغيّر العمولات السابقة أو المعتمدة مطلقاً.',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 12,
                      color: Color(0xFFCBD5E1),
                    ),
                  ),
                ],
              ),
            ),
            if (pendingTariff != null) ...[
              const SizedBox(height: 12),
              RepCard(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Icon(Icons.schedule_rounded, color: p.goldText, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'يوجد تعديل تعرفة مجدول (v${pendingTariff['rateVersion'] ?? '-'}) يسري بتاريخ ${formatRepDateValue(pendingTariff['effectiveFromMs'] ?? pendingTariff['effectiveFrom'] ?? pendingTariff['effectiveAt'], fallback: 'غير محدد')}.',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 14),
            _rateRow('office', 'مكتب عقاري', Icons.business_outlined, _officeCtrl, p),
            _rateRow('chalet', 'شاليه', Icons.villa_outlined, _chaletCtrl, p),
            _rateRow('farm', 'مزرعة', Icons.park_outlined, _farmCtrl, p),
            _rateRow('hall', 'قاعة مناسبات', Icons.celebration_outlined, _hallCtrl, p),
            RepCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: _reasonCtrl,
                    maxLines: 2,
                    style: TextStyle(fontFamily: 'Cairo', color: p.textPrimary),
                    decoration: InputDecoration(
                      labelText: 'سبب تعديل التعرفة (إلزامي للتوثيق)',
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
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: p.textPrimary,
                          side: BorderSide(color: p.border),
                        ),
                        icon: Icon(
                          Icons.calendar_today_outlined,
                          size: 16,
                          color: p.goldText,
                        ),
                        label: Text(
                          _effectiveDate == null
                              ? 'تاريخ السريان: فوراً (اضغط للجدولة)'
                              : 'يسري من: ${formatRepDate(_effectiveDate)}',
                          style: const TextStyle(fontFamily: 'Cairo', fontSize: 12),
                        ),
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: DateTime.now().add(
                              const Duration(days: 1),
                            ),
                            firstDate: DateTime.now(),
                            lastDate: DateTime.now().add(
                              const Duration(days: 365),
                            ),
                          );
                          if (picked != null) {
                            setState(() => _effectiveDate = picked);
                          }
                        },
                      ),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: RepBrandColors.gold,
                          foregroundColor: RepBrandColors.navy,
                        ),
                        icon: const Icon(Icons.preview_outlined, size: 18),
                        label: Text(
                          _saving ? 'جارٍ الحفظ...' : 'معاينة الأثر والحفظ',
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        onPressed: _saving ? null : () => _previewAndSave(data),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            const RepSectionHeader(
              title: 'سجل إصدارات التعرفة السابقة',
              subtitle: 'تاريخ التعديلات المعتمدة ومنفّذ كل تعديل وسببه.',
            ),
            if (history.isEmpty)
              const RepEmptyState(
                icon: Icons.history_toggle_off_rounded,
                title: 'الإصدار الافتراضي الأول (v1) فعّال حالياً',
                description:
                    'مكتب: 5,000 د.ع • شاليه: 7,500 د.ع • مزرعة: 7,500 د.ع • قاعة: 10,000 د.ع.',
              )
            else
              ...history.map((h) {
                final r = h['commissionRates'] is Map
                    ? Map<String, dynamic>.from(h['commissionRates'] as Map)
                    : const <String, dynamic>{};
                final dt = parseRepDate(
                  h['createdAtMs'] ?? h['createdAt'] ?? h['effectiveFromMs'],
                );
                return RepCard(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          RepStatusBadge(
                            label: 'إصدار v${h['rateVersion'] ?? '?'}',
                            color: RepBrandColors.gold,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              (h['updatedByName'] ?? h['updatedBy'] ?? 'الإدارة')
                                  .toString(),
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontWeight: FontWeight.bold,
                                fontSize: 12.5,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                          Text(
                            formatRepDateValue(dt, fallback: 'غير محدد'),
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 11,
                              color: p.textMuted,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'مكتب: ${formatIqd((r['office'] as num?)?.toInt() ?? 5000)} • '
                        'شاليه: ${formatIqd((r['chalet'] as num?)?.toInt() ?? 7500)} • '
                        'مزرعة: ${formatIqd((r['farm'] as num?)?.toInt() ?? 7500)} • '
                        'قاعة: ${formatIqd((r['hall'] as num?)?.toInt() ?? 10000)}',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 12,
                          color: p.textSecondary,
                        ),
                      ),
                      if ((h['reason'] ?? '').toString().isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            'السبب: ${h['reason']}',
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 11.5,
                              color: p.goldText,
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              }),
          ],
        );
      },
    );
  }
}
