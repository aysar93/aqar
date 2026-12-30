import 'dart:io';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../bookings/booking_storage_resolver.dart';
import '../models/rp_models.dart';
import '../services/rp_service.dart';
import '../widgets/rp_verified_badge.dart';

class _RpDocRequirement {
  const _RpDocRequirement({
    required this.docType,
    required this.required,
  });

  final String docType;
  final bool required;
}

/// Owner / Authorized-user view to submit and track Residential Complex Verification.
class RpComplexVerificationView extends StatefulWidget {
  const RpComplexVerificationView({
    super.key,
    required this.projects,
    required this.service,
    this.onRefreshParent,
  });

  final List<RpProject> projects;
  final RpService service;
  final Future<void> Function()? onRefreshParent;

  @override
  State<RpComplexVerificationView> createState() =>
      _RpComplexVerificationViewState();
}

class _RpComplexVerificationViewState extends State<RpComplexVerificationView> {
  final _picker = ImagePicker();
  final _noteCtrl = TextEditingController();
  String? _selectedProjectId;
  bool _loading = false;
  bool _busy = false;
  String _status = 'not_submitted';
  String _reviewNote = '';
  List<Map<String, dynamic>> _docs = [];
  List<Map<String, dynamic>> _history = [];
  String? _feedback;
  String? _error;

  RpProject? get _selectedProject {
    if (widget.projects.isEmpty) return null;
    for (final p in widget.projects) {
      if (p.projectId == _selectedProjectId) return p;
    }
    return widget.projects.first;
  }

  @override
  void initState() {
    super.initState();
    if (widget.projects.isNotEmpty) {
      _selectedProjectId = widget.projects.first.projectId;
      _loadVerification();
    }
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  List<_RpDocRequirement> _requirementsFor(RpProject p) {
    final isCompleted = p.constructionStatus == 'completed';
    final isInvestment =
        p.projectType == 'towers' || p.projectType == 'mixed_use';
    return [
      const _RpDocRequirement(docType: 'owner_identity', required: true),
      const _RpDocRequirement(docType: 'land_deed', required: true),
      const _RpDocRequirement(docType: 'company_registration', required: false),
      _RpDocRequirement(docType: 'investment_license', required: isInvestment),
      const _RpDocRequirement(docType: 'building_permit', required: true),
      const _RpDocRequirement(docType: 'approved_master_plan', required: false),
      const _RpDocRequirement(
          docType: 'official_authorization', required: false),
      if (isCompleted)
        const _RpDocRequirement(
            docType: 'completion_certificate', required: true),
      const _RpDocRequirement(docType: 'additional_document', required: false),
    ];
  }

  Future<void> _loadVerification() async {
    final p = _selectedProject;
    if (p == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await widget.service.manageVerification({
        'action': 'get',
        'projectId': p.projectId,
      });
      final v = Map<String, dynamic>.from(res['verification'] as Map? ?? {});
      if (!mounted) return;
      setState(() {
        _status = (v['status'] ?? p.verificationStatus).toString();
        _reviewNote = (v['reviewNote'] ?? p.verificationNote).toString();
        _noteCtrl.text = (v['submitNote'] ?? '').toString();
        _docs = (v['documents'] as List? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _history = (v['history'] as List? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'تعذر تحميل حالة التوثيق: $e';
      });
    }
  }

  Future<void> _pickAndUploadDocument(String docType) async {
    final p = _selectedProject;
    if (p == null) return;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || uid.isEmpty) {
      setState(() => _error = 'يرجى تسجيل الدخول أولاً لرفع المستندات.');
      return;
    }
    try {
      final picked = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
      );
      if (picked == null) return;
      setState(() {
        _busy = true;
        _error = null;
        _feedback = null;
      });
      final ts = DateTime.now().millisecondsSinceEpoch;
      final storagePath =
          'rp_verifications/${p.projectId}/$uid/${ts}_$docType.jpg';
      final ref = BookingStorageResolver.refFor(storagePath);
      await ref.putFile(
        File(picked.path),
        SettableMetadata(contentType: 'image/jpeg'),
      );
      if (!mounted) return;
      setState(() {
        _docs.removeWhere((d) => d['docType'] == docType);
        _docs.add({
          'docId': '${ts}_$docType',
          'docType': docType,
          'fileName': '${docType}_$ts.jpg',
          'storagePath': storagePath,
          'localPreviewPath': picked.path,
          'status': 'uploaded',
          'uploadedAtMs': ts,
        });
        _feedback = 'تم رفع مستند (${RpLabels.verificationDocType(docType)}) بنجاح.';
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'تعذر رفع المستند إلى التخزين الخاص: $e';
      });
    }
  }

  Future<void> _submit({required bool asDraft}) async {
    final p = _selectedProject;
    if (p == null) return;
    if (!asDraft && _docs.isEmpty) {
      setState(() =>
          _error = 'يرجى إرفاق مستند واحد على الأقل قبل تقديم طلب التوثيق.');
      return;
    }
    if (RpContactGuard.containsContactLeakage(_noteCtrl.text)) {
      setState(() => _error =
          'يُمنع تضمين أرقام هاتف أو روابط خارجية في ملاحظات التوثيق.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _feedback = null;
    });
    try {
      final cleanDocs = _docs
          .map((d) => {
                'docId': d['docId'],
                'docType': d['docType'],
                'fileName': d['fileName'],
                'storagePath': d['storagePath'],
                'status': d['status'] ?? 'uploaded',
                'uploadedAtMs': d['uploadedAtMs'],
              })
          .toList();
      await widget.service.manageVerification({
        'action': asDraft ? 'save_draft' : 'submit',
        'projectId': p.projectId,
        'documents': cleanDocs,
        'note': _noteCtrl.text.trim(),
      });
      if (!mounted) return;
      setState(() {
        _busy = false;
        _feedback = asDraft
            ? 'تم حفظ مسودة طلب التوثيق بنجاح.'
            : 'تم تقديم طلب توثيق المجمع السكني للمراجعة بنجاح.';
      });
      await _loadVerification();
      await widget.onRefreshParent?.call();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'تعذر إرسال طلب التوثيق: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final iconColor = RpPalette.iconColor(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final p = _selectedProject;

    if (p == null) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(20),
          child: Text('لا توجد مجمعات مسجلة لتقديم طلب التوثيق.'),
        ),
      );
    }

    final reqs = _requirementsFor(p);
    final canEdit = _status != 'under_review';

    return Directionality(
      textDirection: TextDirection.rtl,
      child: ListView(
        padding: EdgeInsets.fromLTRB(
            14, 14, 14, 24 + MediaQuery.viewPaddingOf(context).bottom),
        children: [
          Card(
            color: cardBg,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'توثيق المجمع السكني',
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                      ),
                      if (_status == 'verified') const RpVerifiedBadge(),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'تخضع المستندات المقدمة لمراجعة إدارة المنصة وفق إجراءات التوثيق المعتمدة لديها، ولا تُعرض للعامة أو العملاء.',
                    style: TextStyle(fontSize: 12, color: iconColor),
                  ),
                  const SizedBox(height: 10),
                  if (widget.projects.length > 1)
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: p.projectId,
                      decoration: const InputDecoration(
                        labelText: 'المجمع السكني',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: [
                        for (final proj in widget.projects)
                          DropdownMenuItem(
                            value: proj.projectId,
                            child: Text(proj.name,
                                overflow: TextOverflow.ellipsis),
                          ),
                      ],
                      onChanged: (v) {
                        if (v != null && v != _selectedProjectId) {
                          setState(() => _selectedProjectId = v);
                          _loadVerification();
                        }
                      },
                    ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text('حالة التوثيق:',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      Chip(
                        label: Text(RpLabels.verificationStatus(_status),
                            style: const TextStyle(fontSize: 12)),
                      ),
                    ],
                  ),
                  if (_reviewNote.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: RpPalette.gold.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        'ملاحظات الإدارة: $_reviewNote',
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (_feedback != null)
            Card(
              color: Colors.green.withValues(alpha: 0.12),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Text(_feedback!, style: const TextStyle(fontSize: 12.5)),
              ),
            ),
          if (_error != null)
            Card(
              color: Colors.red.withValues(alpha: 0.12),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Text(_error!, style: const TextStyle(fontSize: 12.5)),
              ),
            ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Center(child: CircularProgressIndicator()),
            )
          else ...[
            const SizedBox(height: 8),
            Card(
              color: cardBg,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'المستندات المطلوبة (مكيّفة حسب نوع ومرحلة المجمع)',
                      style:
                          TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    for (final req in reqs) ...[
                      Builder(
                        builder: (context) {
                          final attached = _docs
                              .where((d) => d['docType'] == req.docType)
                              .toList();
                          final hasDoc = attached.isNotEmpty;
                          final localPath = hasDoc
                              ? (attached.first['localPreviewPath'] ?? '')
                                  .toString()
                              : '';
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: localPath.isNotEmpty &&
                                    File(localPath).existsSync()
                                ? ClipRRect(
                                    borderRadius: BorderRadius.circular(6),
                                    child: Image.file(
                                      File(localPath),
                                      width: 40,
                                      height: 40,
                                      fit: BoxFit.cover,
                                    ),
                                  )
                                : Icon(
                                    hasDoc
                                        ? Icons.check_circle_outline
                                        : Icons.upload_file_outlined,
                                    color: iconColor,
                                  ),
                            title: Text(
                              RpLabels.verificationDocType(req.docType),
                              style: const TextStyle(
                                  fontSize: 13, fontWeight: FontWeight.w600),
                            ),
                            subtitle: Text(
                              '${req.required ? 'إلزامي' : 'اختياري'} · ${hasDoc ? 'مرفق (${attached.first['fileName'] ?? 'مستند'})' : 'غير مرفق'}',
                              style: TextStyle(fontSize: 11.5, color: iconColor),
                            ),
                            trailing: canEdit
                                ? Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (hasDoc)
                                        IconButton(
                                          tooltip: 'حذف المستند',
                                          icon: Icon(Icons.delete_outline,
                                              size: 18, color: iconColor),
                                          onPressed: _busy
                                              ? null
                                              : () => setState(() =>
                                                  _docs.removeWhere((d) =>
                                                      d['docType'] ==
                                                      req.docType)),
                                        ),
                                      TextButton(
                                        onPressed: _busy
                                            ? null
                                            : () => _pickAndUploadDocument(
                                                req.docType),
                                        child:
                                            Text(hasDoc ? 'استبدال' : 'إرفاق'),
                                      ),
                                    ],
                                  )
                                : null,
                          );
                        },
                      ),
                      const Divider(height: 1),
                    ],
                    const SizedBox(height: 10),
                    TextField(
                      controller: _noteCtrl,
                      enabled: canEdit && !_busy,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'ملاحظات إضافية للإدارة (اختياري)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (canEdit)
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton(
                            onPressed:
                                _busy ? null : () => _submit(asDraft: true),
                            child: const Text('حفظ مسودة'),
                          ),
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: RpPalette.gold,
                              foregroundColor: RpPalette.navy,
                            ),
                            onPressed:
                                _busy ? null : () => _submit(asDraft: false),
                            child: Text(_busy
                                ? 'جاري الإرسال...'
                                : (_status == 'needs_documents' ||
                                        _status == 'rejected'
                                    ? 'إعادة تقديم الطلب'
                                    : 'تقديم طلب التوثيق')),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
            if (_history.isNotEmpty) ...[
              const SizedBox(height: 10),
              Card(
                color: cardBg,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text('سجل مراجعة التوثيق',
                          style: TextStyle(
                              fontSize: 14, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 6),
                      for (final h in _history.reversed)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            '${RpLabels.verificationStatus((h['previousStatus'] ?? '').toString())} ← ${RpLabels.verificationStatus((h['newStatus'] ?? '').toString())}',
                            style: const TextStyle(
                                fontSize: 12.5, fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text((h['note'] ?? '').toString(),
                              style: const TextStyle(fontSize: 11.5)),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

/// Admin-only view to review owner requests AND directly verify any residential complex.
class RpAdminVerificationReviewView extends StatefulWidget {
  const RpAdminVerificationReviewView({
    super.key,
    required this.service,
    required this.onRefreshParent,
    this.projects = const [],
    this.initialProjectId,
  });

  final RpService service;
  final Future<void> Function() onRefreshParent;
  final List<RpProject> projects;
  final String? initialProjectId;

  @override
  State<RpAdminVerificationReviewView> createState() =>
      _RpAdminVerificationReviewViewState();
}

class _RpAdminVerificationReviewViewState
    extends State<RpAdminVerificationReviewView> {
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String _filter = 'all'; // all | owner_requests | direct_eligible | verified
  List<Map<String, dynamic>> _items = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await widget.service.manageVerification({'action': 'list'});
      if (!mounted) return;
      final fetched = (res['items'] as List? ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();

      // Merge all complexes so Admin can directly verify ANY complex even without an owner request.
      final byId = <String, Map<String, dynamic>>{};
      for (final item in fetched) {
        final pid = (item['projectId'] ?? '').toString();
        if (pid.isNotEmpty) byId[pid] = item;
      }
      for (final p in widget.projects) {
        if (!byId.containsKey(p.projectId)) {
          byId[p.projectId] = {
            'projectId': p.projectId,
            'projectName': p.name,
            'city': p.city,
            'status': p.verificationStatus,
            'verificationSource': p.verificationSource,
            'reviewedByAdminName': p.verificationReviewedByName,
            'reviewedAtMs': p.verificationReviewedAtMs,
            'documents': const <Map<String, dynamic>>[],
            'history': const <Map<String, dynamic>>[],
            'hasOwnerRequest': false,
          };
        } else {
          byId[p.projectId]!['city'] ??= p.city;
          byId[p.projectId]!['projectName'] ??= p.name;
        }
      }

      final merged = byId.values.toList();
      if (widget.initialProjectId != null &&
          widget.initialProjectId!.isNotEmpty) {
        merged.sort((a, b) {
          if (a['projectId'] == widget.initialProjectId) return -1;
          if (b['projectId'] == widget.initialProjectId) return 1;
          return 0;
        });
      }

      setState(() {
        _items = merged;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'تعذر تحميل ملفات توثيق المجمعات: $e';
      });
    }
  }

  String _formatDate(dynamic ms) {
    if (ms is! num || ms <= 0) return '—';
    final dt = DateTime.fromMillisecondsSinceEpoch(ms.toInt()).toLocal();
    return '${dt.year}/${dt.month.toString().padLeft(2, '0')}/${dt.day.toString().padLeft(2, '0')} '
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _decide(
    String projectId,
    String action, {
    bool requireNote = false,
    bool directAdmin = false,
    String? dialogTitle,
    String? noteHint,
  }) async {
    String note = '';
    if (requireNote || directAdmin) {
      final ctrl = TextEditingController();
      final res = await showDialog<String>(
        context: context,
        builder: (ctx) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text(dialogTitle ?? 'تأكيد قرار التوثيق'),
            content: SingleChildScrollView(
              child: TextField(
                controller: ctrl,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: noteHint ??
                      (requireNote
                          ? 'السبب أو المستندات المطلوبة *'
                          : 'ملاحظات التوثيق الإداري (اختياري)'),
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('إلغاء')),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: RpPalette.gold,
                  foregroundColor: RpPalette.navy,
                ),
                onPressed: () {
                  final text = ctrl.text.trim();
                  if (requireNote && text.isEmpty) return;
                  Navigator.pop(ctx, text);
                },
                child: const Text('تأكيد'),
              ),
            ],
          ),
        ),
      );
      ctrl.dispose();
      if (res == null) return;
      if (requireNote && res.isEmpty) return;
      note = res;
    }
    setState(() => _busy = true);
    try {
      await widget.service.manageVerification({
        'action': action,
        'projectId': projectId,
        'note': note,
        if (directAdmin) 'directAdmin': true,
      });
      await _load();
      await widget.onRefreshParent();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(action == 'approve'
                ? 'تم اعتماد توثيق المجمع بنجاح'
                : 'تم تحديث حالة توثيق المجمع بنجاح'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر تنفيذ القرار: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<Map<String, dynamic>> get _filteredItems {
    return _items.where((item) {
      final status = (item['status'] ?? 'not_submitted').toString();
      final source = (item['verificationSource'] ?? '').toString();
      final hasOwnerReq = source == 'owner_request' ||
          item['submittedAtMs'] != null ||
          ((item['documents'] as List?)?.isNotEmpty == true);
      switch (_filter) {
        case 'owner_requests':
          return hasOwnerReq;
        case 'direct_eligible':
          return status != 'verified';
        case 'verified':
          return status == 'verified';
        default:
          return true;
      }
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final bottomSafe = MediaQuery.viewPaddingOf(context).bottom;
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!, textAlign: TextAlign.center),
            TextButton(onPressed: _load, child: const Text('إعادة المحاولة')),
          ],
        ),
      );
    }
    final filtered = _filteredItems;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: EdgeInsets.fromLTRB(14, 14, 14, 24 + bottomSafe),
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final f in const [
                    ('all', 'الكل'),
                    ('owner_requests', 'طلبات الملاك'),
                    ('direct_eligible', 'متاح للتوثيق المباشر'),
                    ('verified', 'الموثقة'),
                  ])
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: ChoiceChip(
                        label: Text(f.$2),
                        selected: _filter == f.$1,
                        onSelected: (_) => setState(() => _filter = f.$1),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            if (filtered.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 32),
                child: Center(
                    child: Text('لا توجد مجمعات مطابقة للتصفية الحالية.')),
              )
            else
              for (final item in filtered) ...[
                _buildAdminItemCard(item, cardBg),
                const SizedBox(height: 10),
              ],
          ],
        ),
      ),
    );
  }

  Widget _buildAdminItemCard(Map<String, dynamic> item, Color cardBg) {
    final pid = (item['projectId'] ?? '').toString();
    final name = (item['projectName'] ?? pid).toString();
    final status = (item['status'] ?? 'not_submitted').toString();
    final source = (item['verificationSource'] ?? '').toString();
    final adminName = (item['reviewedByAdminName'] ?? '').toString();
    final reviewedAt = _formatDate(item['reviewedAtMs']);
    final docs =
        (item['documents'] as List? ?? []).whereType<Map>().toList();
    final history =
        (item['history'] as List? ?? []).whereType<Map>().toList();
    final hasOwnerReq = source == 'owner_request' ||
        item['submittedAtMs'] != null ||
        docs.isNotEmpty;
    final sourceLabel = source.isNotEmpty
        ? RpLabels.verificationSource(source)
        : (hasOwnerReq
            ? 'طلب مقدم من المالك'
            : 'بدون طلب مسبق — متاح للتوثيق المباشر');

    return Card(
      color: cardBg,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(name,
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 15)),
                ),
                if (status == 'verified')
                  const RpVerifiedBadge(compact: true)
                else
                  Chip(
                    label: Text(RpLabels.verificationStatus(status),
                        style: const TextStyle(fontSize: 11.5)),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text('مصدر التوثيق: $sourceLabel',
                style: const TextStyle(
                    fontSize: 12.5, fontWeight: FontWeight.w600)),
            if (adminName.isNotEmpty)
              Text('المسؤول المنفذ: $adminName · التاريخ: $reviewedAt',
                  style: const TextStyle(fontSize: 12)),
            Text('عدد المستندات المتوفرة: ${docs.length}',
                style: const TextStyle(fontSize: 12)),
            for (final d in docs)
              Text(
                '• ${RpLabels.verificationDocType((d['docType'] ?? '').toString())} (${d['fileName'] ?? ''})',
                style: const TextStyle(fontSize: 11.5),
              ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (status != 'verified')
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: RpPalette.gold,
                      foregroundColor: RpPalette.navy,
                    ),
                    onPressed: _busy
                        ? null
                        : () => _decide(
                              pid,
                              'approve',
                              directAdmin: !hasOwnerReq,
                              dialogTitle: !hasOwnerReq
                                  ? 'توثيق مباشر من الإدارة'
                                  : 'اعتماد طلب التوثيق',
                              noteHint: 'ملاحظات اعتماد التوثيق (اختياري)',
                            ),
                    icon: const Icon(Icons.verified_outlined, size: 17),
                    label: Text(!hasOwnerReq
                        ? 'توثيق مباشر من الإدارة'
                        : 'اعتماد التوثيق'),
                  ),
                OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () => _decide(pid, 'request_documents',
                          requireNote: true,
                          dialogTitle: 'طلب مستندات إضافية'),
                  child: const Text('طلب مستندات'),
                ),
                OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () => _decide(pid, 'reject',
                          requireNote: true, dialogTitle: 'رفض التوثيق'),
                  child: const Text('رفض'),
                ),
                if (status == 'verified')
                  OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => _decide(pid, 'suspend',
                            requireNote: true,
                            dialogTitle: 'تعليق / إلغاء التوثيق'),
                    child: const Text('تعليق التوثيق'),
                  ),
              ],
            ),
            if (history.isNotEmpty) ...[
              const SizedBox(height: 8),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text('سجل تغييرات التوثيق (${history.length})',
                    style: const TextStyle(
                        fontSize: 12.5, fontWeight: FontWeight.w600)),
                children: [
                  for (final h in history.reversed)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        '${RpLabels.verificationStatus((h['previousStatus'] ?? '').toString())} ← ${RpLabels.verificationStatus((h['newStatus'] ?? '').toString())}',
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        '${(h['actorName'] ?? h['actorRole'] ?? '').toString()} · ${_formatDate(h['timestampMs'])}\n${(h['note'] ?? '').toString()}',
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
