import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../models/representative_models.dart';
import '../services/representative_export_service.dart';
import '../services/representative_service.dart';
import '../widgets/rep_ui_kit.dart';

/// Enhanced Immutable Audit Logs Console ("سجل التدقيق") with plain-Arabic
/// guidance, search, category filter, financial highlight, tap-to-inspect
/// old/new values dialog, and CSV export.
class AdminAuditLogsTab extends StatefulWidget {
  final RepresentativeService service;

  const AdminAuditLogsTab({super.key, required this.service});

  @override
  State<AdminAuditLogsTab> createState() => _AdminAuditLogsTabState();
}

class _AdminAuditLogsTabState extends State<AdminAuditLogsTab> {
  String _search = '';
  String _category = 'all';

  bool _isFinancialOrSensitive(String action) {
    final a = action.toLowerCase();
    return a.contains('payout') ||
        a.contains('commission') ||
        a.contains('tariff') ||
        a.contains('terminated') ||
        a.contains('dispute');
  }

  String _actionLabelAr(String action) {
    switch (action) {
      case 'rep_promoted':
        return 'ترقية مستخدم إلى مندوب';
      case 'rep_updated':
        return 'تعديل بيانات مندوب';
      case 'rep_status_suspended':
        return 'إيقاف مندوب مؤقتاً';
      case 'rep_status_active':
        return 'إعادة تفعيل مندوب';
      case 'rep_status_terminated':
        return 'إنهاء صفة مندوب';
      case 'tariff_updated':
        return 'تعديل تعرفة العمولات';
      case 'settings_updated':
        return 'تحديث إعدادات النظام';
      case 'area_upsert':
        return 'إضافة/تعديل منطقة';
      case 'area_assign':
        return 'توزيع مندوبين على منطقة';
      case 'area_toggle':
        return 'تفعيل/إيقاف منطقة';
      case 'area_delete':
        return 'حذف منطقة';
      case 'commission_issued_on_publish':
        return 'إصدار عمولة عند النشر';
      case 'commission_approved':
        return 'اعتماد عمولة للصرف';
      case 'commission_rejected':
        return 'رفض عمولة';
      case 'payout_recorded':
        return 'تسجيل عملية صرف';
      case 'dispute_opened':
        return 'فتح نزاع إحالة';
      case 'dispute_resolved_original':
      case 'dispute_resolved_reassigned':
      case 'dispute_resolved_split':
      case 'dispute_rejected':
        return 'حسم نزاع إحالة';
      default:
        return action;
    }
  }

  bool _matchesCategory(Map<String, dynamic> m) {
    if (_category == 'all') return true;
    final cat = (m['category'] ?? '').toString().toLowerCase();
    final act = (m['action'] ?? '').toString().toLowerCase();
    switch (_category) {
      case 'financial':
        return cat == 'financial' ||
            act.contains('commission') ||
            act.contains('payout');
      case 'tariff':
        return cat == 'tariff' ||
            act.contains('tariff') ||
            act.contains('settings');
      case 'area':
        return cat == 'area' || act.contains('area');
      case 'profile':
        return cat == 'profile' || act.startsWith('rep_');
      case 'dispute':
        return cat == 'dispute' ||
            act.contains('dispute') ||
            act.contains('attribution');
      default:
        return true;
    }
  }

  void _showLogDetail(Map<String, dynamic> m, DateTime? dt) {
    final p = RepPalette.of(context);
    final action = (m['action'] ?? 'audit_event').toString();
    showRepDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: p.surface,
          title: Text(
            _actionLabelAr(action),
            style: TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
              color: p.textPrimary,
            ),
          ),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                _detailLine('العملية التقنية', action, p, ltr: true),
                _detailLine('معرف السجل', (m['auditId'] ?? '-').toString(), p, ltr: true),
                _detailLine(
                  'المنفّذ',
                  '${(m['actorName'] ?? '').toString().isNotEmpty ? '${m['actorName']} — ' : ''}${m['actorUid'] ?? '-'} (${m['actorRole'] ?? '-'})',
                  p,
                ),
                _detailLine(
                  'الكيان المتأثر',
                  '${m['entityType'] ?? '-'}/${m['entityId'] ?? '-'}',
                  p,
                  ltr: true,
                ),
                _detailLine('التاريخ', formatRepDate(dt), p),
                if ((m['reason'] ?? '').toString().isNotEmpty)
                  _detailLine('السبب', m['reason'].toString(), p),
                if (m['oldValue'] != null)
                  _detailLine('القيمة السابقة', m['oldValue'].toString(), p),
                if (m['newValue'] != null)
                  _detailLine('القيمة الجديدة', m['newValue'].toString(), p),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(
                'إغلاق',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                  color: p.goldText,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _detailLine(String k, String v, RepPalette p, {bool ltr = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            k,
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 11.5,
              color: p.textMuted,
            ),
          ),
          ltr
              ? LtrTokenText(
                  v,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                )
              : Text(
                  v,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
        ],
      ),
    );
  }

  late final Stream<QuerySnapshot<Map<String, dynamic>>> _cachedAuditLogsStream =
      widget.service.streamAuditLogs(limit: 120);

  @override
  Widget build(BuildContext context) {
    final p = RepPalette.of(context);
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _cachedAuditLogsStream,
      builder: (context, snap) {
        if (snap.hasError) {
          return RepErrorState(
            message: 'تعذر تحميل سجل التدقيق: ${snap.error}',
            onRetry: () => setState(() {}),
          );
        }
        if (snap.connectionState == ConnectionState.waiting && !snap.hasData) {
          return const RepLoadingState(label: 'جارٍ تحميل سجل التدقيق...');
        }
        final all = (snap.data?.docs ?? []).map((d) => d.data()).toList();
        final filtered = all.where((m) {
          if (!_matchesCategory(m)) return false;
          final q = _search.trim().toLowerCase();
          if (q.isEmpty) return true;
          final blob =
              '${m['action']} ${m['actorUid']} ${m['actorName']} ${m['entityId']} ${m['reason']}'
                  .toLowerCase();
          return blob.contains(q);
        }).toList();

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  RepSectionHeader(
                    title: 'سجل التدقيق غير القابل للتعديل',
                    subtitle:
                        'سجل التدقيق يوثق جميع العمليات الإدارية المهمة، ويساعد على معرفة من غيّر البيانات أو اعتمد العمولة أو نقل المندوب ومتى ولماذا.',
                    trailing: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: p.textPrimary,
                        side: BorderSide(color: p.border),
                      ),
                      icon: Icon(Icons.download_outlined, size: 16, color: p.goldText),
                      label: const Text(
                        'تصدير CSV',
                        style: TextStyle(fontFamily: 'Cairo', fontSize: 12),
                      ),
                      onPressed: filtered.isEmpty
                          ? null
                          : () => RepresentativeExportService.exportExcelCsv(
                              context: context,
                              fileName: 'aqar_rep_audit_logs.csv',
                              shareTitle: 'سجل تدقيق نظام المندوبين',
                              headers: const [
                                'التاريخ',
                                'العملية',
                                'المنفذ',
                                'الدور',
                                'الكيان',
                                'السبب',
                              ],
                              rows: filtered
                                  .map(
                                    (m) => [
                                      formatRepDate(
                                        parseRepDate(
                                          m['timestampMs'] ?? m['createdAt'],
                                        ),
                                      ),
                                      _actionLabelAr((m['action'] ?? '').toString()),
                                      (m['actorName'] ?? m['actorUid'] ?? '').toString(),
                                      (m['actorRole'] ?? '').toString(),
                                      '${m['entityType']}/${m['entityId']}',
                                      (m['reason'] ?? '').toString(),
                                    ],
                                  )
                                  .toList(),
                            ),
                    ),
                  ),
                  TextField(
                    style: TextStyle(fontFamily: 'Cairo', color: p.textPrimary),
                    decoration: InputDecoration(
                      hintText: 'بحث باسم المنفّذ أو المندوب أو المعرف أو السبب...',
                      hintStyle: TextStyle(
                        fontFamily: 'Cairo',
                        color: p.textMuted,
                        fontSize: 12.5,
                      ),
                      prefixIcon: Icon(Icons.search_rounded, color: p.goldText),
                      filled: true,
                      fillColor: p.inputFill,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                    ),
                    onChanged: (v) => setState(() => _search = v),
                  ),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final item in const [
                          ('all', 'الكل'),
                          ('financial', 'مالية وعمولات'),
                          ('tariff', 'التعرفة'),
                          ('area', 'المناطق'),
                          ('profile', 'ملفات المندوبين'),
                          ('dispute', 'إسناد ونزاعات'),
                        ])
                          Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: ChoiceChip(
                              label: Text(
                                item.$2,
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: _category == item.$1
                                      ? RepBrandColors.navy
                                      : p.textPrimary,
                                ),
                              ),
                              selected: _category == item.$1,
                              selectedColor: RepBrandColors.gold,
                              backgroundColor: p.surfaceElevated,
                              onSelected: (_) =>
                                  setState(() => _category = item.$1),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: filtered.isEmpty
                  ? const RepEmptyState(
                      icon: Icons.history_edu_rounded,
                      title: 'لا توجد سجلات مطابقة',
                      description:
                          'جرّب تغيير الفلتر أو البحث لعرض سجلات التدقيق المسجلة.',
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, idx) {
                        final m = filtered[idx];
                        final action = (m['action'] ?? 'audit_event').toString();
                        final dt = parseRepDate(
                          m['timestampMs'] ?? m['createdAt'],
                        );
                        final sensitive = _isFinancialOrSensitive(action);
                        return RepCard(
                          padding: const EdgeInsets.all(12),
                          onTap: () => _showLogDetail(m, dt),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    sensitive
                                        ? Icons.shield_outlined
                                        : Icons.verified_outlined,
                                    size: 16,
                                    color: sensitive
                                        ? p.statusForeground(
                                            RepBrandColors.warning,
                                          )
                                        : p.goldText,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      _actionLabelAr(action),
                                      style: TextStyle(
                                        fontFamily: 'Cairo',
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13,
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
                              const SizedBox(height: 4),
                              Text(
                                'المنفّذ: ${(m['actorName'] ?? '').toString().isNotEmpty ? m['actorName'] : (m['actorUid'] ?? '-')} (${m['actorRole'] ?? '-'})',
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 12,
                                  color: p.textSecondary,
                                ),
                              ),
                              if ((m['reason'] ?? '').toString().isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 3),
                                  child: Text(
                                    'السبب: ${m['reason']}',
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
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}
