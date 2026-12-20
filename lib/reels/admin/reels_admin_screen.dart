import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/widgets/admin_section_nav_bar.dart';
import '../../theme/app_theme.dart';
import '../models/reel_model.dart';
import '../screens/reels_screen.dart';
import '../services/reel_service.dart';

class ReelsAdminScreen extends StatefulWidget {
  const ReelsAdminScreen({super.key});

  @override
  State<ReelsAdminScreen> createState() => _ReelsAdminScreenState();
}

class _ReelsAdminScreenState extends State<ReelsAdminScreen> {
  String _sectionId = 'reels';

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('إدارة الريلز'),
          actions: [
            IconButton(
              tooltip: 'معاينة',
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ReelsScreen()),
              ),
              icon: const Icon(Icons.preview_rounded),
            ),
          ],
        ),
        body: Column(
          children: [
            AdminSectionNavBar(
              selectedId: _sectionId,
              onSelected: (id) => setState(() => _sectionId = id),
              items: const [
                AdminSectionNavItem(
                  id: 'reels',
                  title: 'الريلز',
                  icon: Icons.video_collection_outlined,
                  activeIcon: Icons.video_collection_rounded,
                  itemKey: Key('reels_nav_reels'),
                ),
                AdminSectionNavItem(
                  id: 'analytics',
                  title: 'الإحصائيات',
                  icon: Icons.analytics_outlined,
                  activeIcon: Icons.analytics_rounded,
                  itemKey: Key('reels_nav_analytics'),
                ),
                AdminSectionNavItem(
                  id: 'reports',
                  title: 'البلاغات',
                  icon: Icons.flag_outlined,
                  activeIcon: Icons.flag_rounded,
                  itemKey: Key('reels_nav_reports'),
                ),
                AdminSectionNavItem(
                  id: 'settings',
                  title: 'الإعدادات',
                  icon: Icons.settings_outlined,
                  activeIcon: Icons.settings_rounded,
                  itemKey: Key('reels_nav_settings'),
                ),
              ],
            ),
            Expanded(
              child: IndexedStack(
                index: const ['reels', 'analytics', 'reports', 'settings']
                    .indexOf(_sectionId),
                children: const [
                  _ReelsManagement(),
                  _ReelsAnalytics(),
                  _ReelsReports(),
                  _ReelsSettings(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReelsManagement extends StatefulWidget {
  const _ReelsManagement();
  @override
  State<_ReelsManagement> createState() => _ReelsManagementState();
}

class _ReelsManagementState extends State<_ReelsManagement> {
  String _query = '';
  String _status = 'all';
  String _target = 'all';
  @override
  Widget build(BuildContext context) => Scaffold(
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(children: [
              TextField(
                  onChanged: (v) =>
                      setState(() => _query = v.trim().toLowerCase()),
                  decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'بحث بالعنوان أو التصنيف أو الوسوم')),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                    child: _filter(
                        'الحالة',
                        _status,
                        const {
                          'all': 'الكل',
                          'draft': 'مسودة',
                          'scheduled': 'مجدول',
                          'published': 'منشور',
                          'hidden': 'مخفي',
                          'archived': 'مؤرشف',
                          'expired': 'منتهي'
                        },
                        (v) => setState(() => _status = v))),
                const SizedBox(width: 8),
                Expanded(
                    child: _filter(
                        'النوع',
                        _target,
                        const {
                          'all': 'الكل',
                          'property': 'عقار',
                          'office': 'مكتب',
                          'general': 'عام'
                        },
                        (v) => setState(() => _target = v))),
              ]),
            ]),
          ),
          Expanded(
              child: StreamBuilder<List<ReelModel>>(
            stream: ReelService.instance.adminReels(),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const Center(child: Text('تعذر تحميل البيانات'));
              }
              final reels = (snapshot.data ?? []).where((r) {
                final search = '${r.title} ${r.category} ${r.tags.join(' ')}'
                    .toLowerCase();
                return (_query.isEmpty || search.contains(_query)) &&
                    (_status == 'all' || r.status.name == _status) &&
                    (_target == 'all' || r.targetType.name == _target);
              }).toList();
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              if (reels.isEmpty) {
                return const Center(child: Text('لا توجد ريلز مطابقة'));
              }
              return ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 100),
                  itemCount: reels.length,
                  itemBuilder: (_, i) {
                    final reel = reels[i];
                    return Card(
                        child: ListTile(
                      leading: CircleAvatar(
                          backgroundColor:
                              AppTheme.primaryColor.withValues(alpha: .15),
                          child: const Icon(Icons.play_arrow_rounded,
                              color: AppTheme.primaryColor)),
                      title:
                          Text(reel.title.isEmpty ? 'بدون عنوان' : reel.title),
                      subtitle: Text(
                          '${_statusLabel(reel.status)} • ${reel.category}\n${reel.views} مشاهدة • ${reel.likes} إعجاب • ${reel.saves} حفظ'),
                      isThreeLine: true,
                      trailing: PopupMenuButton<String>(
                          onSelected: (value) async {
                            if (value == 'edit') {
                              Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                      builder: (_) =>
                                          ReelEditorScreen(reel: reel)));
                            }
                            if (value == 'duplicate') await _duplicate(reel);
                            if (value == 'archive') {
                              await FirebaseFirestore.instance
                                  .collection('reels')
                                  .doc(reel.id)
                                  .update({
                                'status': 'archived',
                                'updatedAt': FieldValue.serverTimestamp()
                              });
                            }
                            if (value == 'delete' && context.mounted) {
                              await _delete(context, reel.id);
                            }
                          },
                          itemBuilder: (_) => const [
                                PopupMenuItem(
                                    value: 'edit', child: Text('تعديل')),
                                PopupMenuItem(
                                    value: 'duplicate', child: Text('نسخ')),
                                PopupMenuItem(
                                    value: 'archive', child: Text('أرشفة')),
                                PopupMenuItem(
                                    value: 'delete', child: Text('حذف'))
                              ]),
                      onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => ReelEditorScreen(reel: reel))),
                    ));
                  });
            },
          )),
        ]),
        floatingActionButton: FloatingActionButton.extended(
            onPressed: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const ReelEditorScreen())),
            icon: const Icon(Icons.add),
            label: const Text('إضافة ريل')),
      );

  Widget _filter(String label, String value, Map<String, String> values,
          ValueChanged<String> onChanged) =>
      DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: value,
          decoration: InputDecoration(labelText: label),
          items: values.entries
              .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
              .toList(),
          onChanged: (v) {
            if (v != null) onChanged(v);
          });
  String _statusLabel(ReelStatus status) => const {
        'draft': 'مسودة',
        'scheduled': 'مجدول',
        'published': 'منشور',
        'hidden': 'مخفي',
        'archived': 'مؤرشف',
        'expired': 'منتهي'
      }[status.name]!;
  Future<void> _duplicate(ReelModel reel) =>
      FirebaseFirestore.instance.collection('reels').add({
        'title': '${reel.title} - نسخة',
        'description': reel.description,
        'videoUrl': reel.videoUrl,
        'thumbnailUrl': reel.thumbnailUrl,
        'qualityUrls': reel.qualityUrls,
        'status': 'draft',
        'targetType': reel.targetType.name,
        'propertyId': reel.propertyId,
        'officeId': reel.officeId,
        'category': reel.category,
        'tags': reel.tags,
        'externalUrl': reel.externalUrl,
        'ctaLabel': reel.ctaLabel,
        'isPinned': false,
        'isFeatured': reel.isFeatured,
        'isSponsored': false,
        'sortOrder': reel.sortOrder,
        'views': 0,
        'completions': 0,
        'likes': 0,
        'saves': 0,
        'shares': 0,
        'propertyClicks': 0,
        'externalClicks': 0,
        'reports': 0,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp()
      });
  Future<void> _delete(BuildContext context, String id) async {
    final ok = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
                title: const Text('حذف الريل؟'),
                content: const Text(
                    'سيُحذف الريل نهائيًا من التطبيق، وسيُحذف ملف الفيديو من Cloudflare R2 وجميع الإعجابات والمحفوظات والبلاغات المرتبطة به. لا يمكن التراجع عن هذه العملية. استخدم الأرشفة إذا أردت الاحتفاظ به.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('إلغاء')),
                  TextButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('حذف نهائيًا',
                          style: TextStyle(color: Colors.red)))
                ]));
    if (ok == true) {
      if (!context.mounted) return;
      showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (_) => const Center(child: CircularProgressIndicator()));
      try {
        await ReelService.instance.deleteReel(id);
        if (context.mounted) {
          Navigator.pop(context);
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('تم حذف الريل وملفاته وبياناته نهائيًا')));
        }
      } catch (_) {
        if (context.mounted) {
          Navigator.pop(context);
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('تعذر إكمال الحذف. لم يتم حذف سجل الريل.')));
        }
      }
    }
  }
}

class ReelEditorScreen extends StatefulWidget {
  final ReelModel? reel;
  const ReelEditorScreen({super.key, this.reel});
  @override
  State<ReelEditorScreen> createState() => _ReelEditorScreenState();
}

class _ReelEditorScreenState extends State<ReelEditorScreen> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _title,
      _description,
      _video,
      _thumbnail,
      _external,
      _cta,
      _category,
      _tags,
      _sort;
  String _status = 'draft', _target = 'general';
  String? _propertyId, _officeId;
  bool _pinned = false,
      _featured = false,
      _sponsored = false,
      _uploading = false;
  ReelSettingsModel _settings = ReelSettingsModel.defaults;
  XFile? _pendingVideoFile;
  int? _pendingVideoBytes;
  DateTime? _publishAt, _expiresAt;
  @override
  void initState() {
    super.initState();
    final r = widget.reel;
    _title = TextEditingController(text: r?.title);
    _description = TextEditingController(text: r?.description);
    _video = TextEditingController(text: r?.videoUrl);
    _thumbnail = TextEditingController(text: r?.thumbnailUrl);
    _external = TextEditingController(text: r?.externalUrl);
    _cta = TextEditingController(text: r?.ctaLabel ?? 'مشاهدة الفيديو كاملاً');
    _category = TextEditingController(text: r?.category ?? 'عقارات');
    _tags = TextEditingController(text: r?.tags.join(', '));
    _sort = TextEditingController(text: '${r?.sortOrder ?? 0}');
    _status = r?.status.name ?? 'draft';
    _target = r?.targetType.name ?? 'general';
    _propertyId = r?.propertyId;
    _officeId = r?.officeId;
    _pinned = r?.isPinned ?? false;
    _featured = r?.isFeatured ?? false;
    _sponsored = r?.isSponsored ?? false;
    _publishAt = r?.publishAt;
    _expiresAt = r?.expiresAt;
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final s = await ReelService.instance.getSettings(forceRefresh: true);
    if (mounted) setState(() => _settings = s);
  }

  @override
  void dispose() {
    for (final c in [
      _title,
      _description,
      _video,
      _thumbnail,
      _external,
      _cta,
      _category,
      _tags,
      _sort
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickVideo() async {
    final settings = await ReelService.instance.getSettings(forceRefresh: true);
    if (mounted) setState(() => _settings = settings);
    if (!settings.uploadsEnabled) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          backgroundColor: Color(0xFFDC2626),
          content: Text(
              'تم إيقاف رفع الفيديوهات مؤقتاً من تبويب إعدادات الريلز.'),
        ));
      }
      return;
    }

    final file = await ImagePicker().pickVideo(
      source: ImageSource.gallery,
      maxDuration: Duration(seconds: settings.maxDurationSeconds),
    );
    if (file == null) return;

    try {
      final selectedFile = File(file.path);
      final byteLength = await selectedFile.length();
      await settings.assertValidVideoFile(
        file: selectedFile,
        fileName: file.name,
      );
      if (!mounted) return;
      setState(() {
        _pendingVideoFile = file;
        _pendingVideoBytes = byteLength;
      });
    } on ReelUploadException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        backgroundColor: const Color(0xFFDC2626),
        content: Text(e.messageAr),
      ));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        backgroundColor: const Color(0xFFDC2626),
        content: Text('تعذر فحص الفيديو المختار: $e'),
      ));
    }
  }

  Future<Map<String, dynamic>> _snapshot(String collection, String? id) async {
    if (id == null || id.isEmpty) return {};
    final doc =
        await FirebaseFirestore.instance.collection(collection).doc(id).get();
    final d = doc.data() ?? {};
    return collection == 'properties'
        ? {
            'title': d['title'],
            'location':
                d['location'] ?? '${d['city'] ?? ''} - ${d['areaName'] ?? ''}',
            'area': d['area'],
            'price': d['price'],
            'imageUrl': d['imageUrl']
          }
        : {'name': d['name'], 'logoUrl': d['logoUrl'], 'city': d['city']};
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (_target == 'property' && _propertyId == null ||
        _target == 'office' && _officeId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('اختر العنصر المرتبط بالريل')));
      return;
    }
    if (_video.text.trim().isEmpty && _pendingVideoFile == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        backgroundColor: Color(0xFFDC2626),
        content: Text('يرجى اختيار فيديو أو إدخال رابط فيديو صالح.'),
      ));
      return;
    }

    final previousVideoUrl = _video.text.trim();
    final pendingFile = _pendingVideoFile;
    String? uploadedUrlForCleanup;

    setState(() => _uploading = true);
    try {
      if (pendingFile != null) {
        final url = await ReelService.instance.uploadVideoFile(
          file: File(pendingFile.path),
          fileName: pendingFile.name,
          contentType: ReelSettingsModel.resolveVideoContentType(
            pendingFile.name,
            fallbackMime: pendingFile.mimeType,
          ),
        );
        uploadedUrlForCleanup = url;
        _video.text = url;
      }

      try {
        final propertySnapshot = await _snapshot('properties', _propertyId);
        final officeSnapshot = await _snapshot('offices', _officeId);
        final automaticCover = _target == 'property'
            ? (propertySnapshot['imageUrl'] ?? '').toString()
            : (officeSnapshot['logoUrl'] ?? '').toString();
        final data = <String, dynamic>{
          'title': _title.text.trim(),
          'description': _description.text.trim(),
          'videoUrl': _video.text.trim(),
          'thumbnailUrl': _thumbnail.text.trim().isNotEmpty
              ? _thumbnail.text.trim()
              : automaticCover,
          'qualityUrls': {'auto': _video.text.trim()},
          'status': _status,
          'targetType': _target,
          'propertyId': _target == 'property' ? _propertyId : null,
          'officeId': _target == 'office' ? _officeId : null,
          'category': _category.text.trim(),
          'tags': _tags.text
              .split(',')
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .toList(),
          'externalUrl': _external.text.trim(),
          'ctaLabel': _cta.text.trim(),
          'isPinned': _pinned,
          'isFeatured': _featured,
          'isSponsored': _sponsored,
          'publishAt':
              _publishAt == null ? null : Timestamp.fromDate(_publishAt!),
          'expiresAt':
              _expiresAt == null ? null : Timestamp.fromDate(_expiresAt!),
          'sortOrder': int.tryParse(_sort.text) ?? 0,
          'propertySnapshot': propertySnapshot,
          'officeSnapshot': officeSnapshot,
          'updatedAt': FieldValue.serverTimestamp()
        };
        final collection = FirebaseFirestore.instance.collection('reels');
        if (widget.reel == null) {
          data.addAll({
            'views': 0,
            'completions': 0,
            'likes': 0,
            'saves': 0,
            'shares': 0,
            'propertyClicks': 0,
            'externalClicks': 0,
            'reports': 0,
            'createdAt': FieldValue.serverTimestamp()
          });
          await collection.add(data);
        } else {
          await collection.doc(widget.reel!.id).update(data);
        }
      } catch (firestoreError) {
        _video.text = previousVideoUrl;
        if (uploadedUrlForCleanup != null) {
          try {
            await ReelService.instance
                .deleteUnlinkedVideo(uploadedUrlForCleanup);
          } catch (_) {}
        }
        rethrow;
      }

      if (uploadedUrlForCleanup != null) {
        await ReelService.instance.confirmUploadForUrl(uploadedUrlForCleanup);
      }
      if (widget.reel != null &&
          previousVideoUrl.isNotEmpty &&
          previousVideoUrl != _video.text.trim()) {
        try {
          await ReelService.instance.deleteUnlinkedVideo(previousVideoUrl);
        } catch (_) {}
      }
      if (pendingFile != null) {
        await ReelService.cleanupTempVideoFile(File(pendingFile.path));
      }

      _pendingVideoFile = null;
      _pendingVideoBytes = null;
      if (mounted) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          backgroundColor: Color(0xFF16A34A),
          content: Text('تم حفظ الريل ونشر بياناته بنجاح.'),
        ));
        Navigator.pop(context, true);
      }
    } on ReelUploadException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          backgroundColor: const Color(0xFFDC2626),
          duration: const Duration(seconds: 5),
          content: Text(e.messageAr),
        ));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          backgroundColor: const Color(0xFFDC2626),
          duration: const Duration(seconds: 5),
          content: Text('تعذر حفظ الريل أو رفع الفيديو: $e'),
        ));
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !_uploading,
      child: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
              appBar: AppBar(
              title: Text(widget.reel == null ? 'إضافة ريل' : 'تعديل الريل')),
          body: Form(
              key: _form,
              child: ListView(padding: const EdgeInsets.all(16), children: [
                _field(_title, 'العنوان', required: true),
                _field(_description, 'الوصف', lines: 3),
                Row(children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: TextFormField(
                        controller: _video,
                        decoration: InputDecoration(
                          labelText: 'رابط الفيديو في R2',
                          helperText:
                              'الحد الأقصى: ${_settings.adminMaxSizeMb} MB • الصيغ: ${_settings.allowedExtensionsLabel}',
                        ),
                        validator: (v) {
                          if (_pendingVideoFile != null) return null;
                          if (v == null || v.trim().isEmpty) {
                            return 'أدخل رابط الفيديو أو اختر ملف فيديو';
                          }
                          return null;
                        },
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                      tooltip: 'اختيار فيديو من الجهاز',
                      onPressed: _uploading ? null : _pickVideo,
                      style: IconButton.styleFrom(
                        backgroundColor: AppTheme.primaryColor,
                        foregroundColor: const Color(0xFF0F172A),
                      ),
                      icon: _uploading
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Color(0xFF0F172A),
                              ))
                          : const Icon(Icons.upload_rounded))
                ]),
                if (_pendingVideoFile != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        isDense: true,
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.video_file_rounded,
                              color: AppTheme.primaryColor, size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'سيُرفع عند الحفظ: \u2066${_pendingVideoFile!.name}\u2069 (\u2066${((_pendingVideoBytes ?? 0) / (1024 * 1024)).toStringAsFixed(1)} MB\u2069)',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                          IconButton(
                            onPressed: _uploading
                                ? null
                                : () {
                                    final removed = _pendingVideoFile;
                                    setState(() {
                                      _pendingVideoFile = null;
                                      _pendingVideoBytes = null;
                                    });
                                    if (removed != null) {
                                      ReelService.cleanupTempVideoFile(
                                        File(removed.path),
                                      );
                                    }
                                  },
                            icon: const Icon(Icons.close, size: 18),
                          ),
                        ],
                      ),
                    ),
                  ),
                _field(_thumbnail, 'صورة غلاف الريل (اختياري)',
                    helper:
                        'تظهر قبل تشغيل الفيديو وأثناء التحميل. اتركها فارغة لاستخدام صورة العقار أو شعار المكتب تلقائيًا.'),
                DropdownButtonFormField(
                    isExpanded: true,
                    initialValue: _target,
                    decoration: const InputDecoration(labelText: 'نوع الربط'),
                    items: const [
                      DropdownMenuItem(
                          value: 'general', child: Text('ريل عام')),
                      DropdownMenuItem(
                          value: 'property', child: Text('مرتبط بعقار')),
                      DropdownMenuItem(
                          value: 'office', child: Text('مرتبط بمكتب'))
                    ],
                    onChanged: (v) => setState(() => _target = v!)),
                const SizedBox(height: 12),
                if (_target == 'property')
                  _documentSelector('properties', _propertyId, 'اختر العقار',
                      (v) => setState(() => _propertyId = v)),
                if (_target == 'office')
                  _documentSelector('offices', _officeId, 'اختر المكتب',
                      (v) => setState(() => _officeId = v)),
                _field(_category, 'التصنيف'),
                _field(_tags, 'كلمات البحث (اختياري)',
                    helper:
                        'تساعدك في البحث والتصنيف داخل الإدارة، مثل: الرمادي، للبيع، بيت. افصل بينها بفاصلة.'),
                _field(_external, 'الرابط الخارجي'),
                _field(_cta, 'نص زر الرابط'),
                _field(_sort, 'الترتيب', keyboard: TextInputType.number),
                DropdownButtonFormField(
                    isExpanded: true,
                    initialValue: _status,
                    decoration: const InputDecoration(labelText: 'الحالة'),
                    items: const {
                      'draft': 'مسودة',
                      'scheduled': 'مجدول',
                      'published': 'منشور',
                      'hidden': 'مخفي',
                      'archived': 'مؤرشف',
                      'expired': 'منتهي'
                    }
                        .entries
                        .map((e) => DropdownMenuItem(
                            value: e.key, child: Text(e.value)))
                        .toList(),
                    onChanged: (v) => setState(() => _status = v!)),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(
                      child: _date('موعد النشر', _publishAt,
                          (v) => setState(() => _publishAt = v))),
                  const SizedBox(width: 8),
                  Expanded(
                      child: _date('تاريخ الانتهاء', _expiresAt,
                          (v) => setState(() => _expiresAt = v)))
                ]),
                SwitchListTile(
                    value: _pinned,
                    onChanged: (v) => setState(() => _pinned = v),
                    title: const Text('مثبت')),
                SwitchListTile(
                    value: _featured,
                    onChanged: (v) => setState(() => _featured = v),
                    title: const Text('مميز')),
                SwitchListTile(
                    value: _sponsored,
                    onChanged: (v) => setState(() => _sponsored = v),
                    title: const Text('ممول')),
                const SizedBox(height: 20),
                ElevatedButton.icon(
                    onPressed: _uploading ? null : _save,
                    icon: _uploading
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Theme.of(context).colorScheme.onPrimary,
                            ),
                          )
                        : const Icon(Icons.save_rounded),
                    label: Text(_uploading ? 'جارٍ الرفع والحفظ...' : 'حفظ الريل')),
              ])))));
  Widget _field(TextEditingController c, String label,
          {bool required = false,
          int lines = 1,
          TextInputType? keyboard,
          String? helper}) =>
      Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TextFormField(
              controller: c,
              maxLines: lines,
              keyboardType: keyboard,
              decoration: InputDecoration(labelText: label, helperText: helper),
              validator: required
                  ? (v) =>
                      v == null || v.trim().isEmpty ? 'هذا الحقل مطلوب' : null
                  : null));
  Widget _documentSelector(String collection, String? value, String label,
          ValueChanged<String?> changed) =>
      Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: FirebaseFirestore.instance
                  .collection(collection)
                  .limit(200)
                  .snapshots(),
              builder: (_, s) {
                final docs = s.data?.docs ?? [];
                final selectedDocs = docs.where((d) => d.id == value).toList();
                final selected =
                    selectedDocs.isEmpty ? null : selectedDocs.first;
                final data = selected?.data();
                final title =
                    (data?['title'] ?? data?['name'] ?? label).toString();
                final detail = collection == 'properties' && data != null
                    ? 'رقم الإعلان: ${data['adNumber'] ?? '-'}  •  ${data['location'] ?? data['city'] ?? ''}'
                    : data == null
                        ? 'اضغط للبحث والاختيار'
                        : '${data['city'] ?? ''}';
                return InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () async {
                    final picked = await _showDocumentPicker(
                        collection, label, docs, value);
                    if (picked != null) changed(picked);
                  },
                  child: InputDecorator(
                    decoration: InputDecoration(
                        labelText: label,
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: const Icon(Icons.arrow_drop_down_rounded)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title,
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                        const SizedBox(height: 3),
                        Text(detail,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall),
                      ],
                    ),
                  ),
                );
              }));

  Future<String?> _showDocumentPicker(
      String collection,
      String label,
      List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
      String? selectedId) async {
    var query = '';
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          final normalized = query.trim().toLowerCase();
          final filtered = docs.where((doc) {
            final d = doc.data();
            final searchable = [
              d['title'],
              d['name'],
              d['adNumber'],
              d['propertyNumber'],
              d['location'],
              d['city'],
              d['areaName'],
              d['district'],
              doc.id
            ].whereType<Object>().join(' ').toLowerCase();
            return normalized.isEmpty || searchable.contains(normalized);
          }).toList();
          return FractionallySizedBox(
            heightFactor: .88,
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: Column(children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: TextField(
                    autofocus: true,
                    onChanged: (value) => setSheetState(() => query = value),
                    decoration: InputDecoration(
                      labelText: 'ابحث في $label',
                      hintText: collection == 'properties'
                          ? 'العنوان، رقم الإعلان، المنطقة أو المدينة'
                          : 'اسم المكتب أو المدينة',
                      prefixIcon: const Icon(Icons.search_rounded),
                    ),
                  ),
                ),
                Expanded(
                  child: filtered.isEmpty
                      ? const Center(child: Text('لا توجد نتائج مطابقة'))
                      : ListView.separated(
                          itemCount: filtered.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (_, index) {
                            final doc = filtered[index];
                            final d = doc.data();
                            final title =
                                (d['title'] ?? d['name'] ?? doc.id).toString();
                            final subtitle = collection == 'properties'
                                ? 'رقم الإعلان: ${d['adNumber'] ?? '-'}  •  ${d['location'] ?? d['city'] ?? ''}'
                                : '${d['city'] ?? ''}';
                            return ListTile(
                              selected: doc.id == selectedId,
                              leading: Icon(collection == 'properties'
                                  ? Icons.home_work_rounded
                                  : Icons.business_rounded),
                              title: Text(title),
                              subtitle: Text(subtitle),
                              trailing: doc.id == selectedId
                                  ? const Icon(Icons.check_circle,
                                      color: AppTheme.primaryColor)
                                  : null,
                              onTap: () => Navigator.pop(sheetContext, doc.id),
                            );
                          }),
                ),
              ]),
            ),
          );
        },
      ),
    );
  }

  Widget _date(String label, DateTime? date, ValueChanged<DateTime?> changed) =>
      OutlinedButton.icon(
          onPressed: () async {
            final d = await showDatePicker(
                context: context,
                initialDate: date ?? DateTime.now(),
                firstDate: DateTime.now().subtract(const Duration(days: 1)),
                lastDate: DateTime.now().add(const Duration(days: 1825)));
            if (d != null && mounted) {
              final t = await showTimePicker(
                  context: context,
                  initialTime: TimeOfDay.fromDateTime(date ?? DateTime.now()));
              changed(DateTime(
                  d.year, d.month, d.day, t?.hour ?? 0, t?.minute ?? 0));
            }
          },
          icon: const Icon(Icons.event),
          label: Text(date == null
              ? label
              : '${date.year}/${date.month}/${date.day} ${date.hour}:${date.minute.toString().padLeft(2, '0')}'));
}

class _ReelsAnalytics extends StatelessWidget {
  const _ReelsAnalytics();
  @override
  Widget build(BuildContext context) =>
      StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance.collection('reels').snapshots(),
        builder: (_, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final docs = snapshot.data!.docs;
          int total(String key) => docs.fold(
              0,
              (current, doc) =>
                  current + ((doc.data()[key] as num?)?.toInt() ?? 0));
          final metrics = <String, int>{
            'الريلز': docs.length,
            'المشاهدات': total('views'),
            'الإكمال': total('completions'),
            'الإعجابات': total('likes'),
            'الحفظ': total('saves'),
            'المشاركات': total('shares'),
            'ضغطات العقارات': total('propertyClicks'),
            'ضغطات المكاتب': total('officeClicks'),
            'ضغطات الروابط': total('externalClicks'),
          };
          final isDark = Theme.of(context).brightness == Brightness.dark;
          final metricColor =
              isDark ? AppTheme.primaryColor : const Color(0xFF8C672A);
          return GridView.count(
            crossAxisCount: 2,
            padding: const EdgeInsets.all(16),
            childAspectRatio: 1.5,
            children: metrics.entries
                .map((entry) => Card(
                        child: Center(
                            child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                          Text('${entry.value}',
                              style: TextStyle(
                                  fontSize: 28,
                                  color: metricColor,
                                  fontWeight: FontWeight.bold)),
                          Text(entry.key)
                        ]))))
                .toList(),
          );
        },
      );
}

class _ReelsReports extends StatelessWidget {
  const _ReelsReports();
  @override
  Widget build(BuildContext context) =>
      StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('reel_reports')
            .orderBy('createdAt', descending: true)
            .snapshots(),
        builder: (_, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.data!.docs.isEmpty) {
            return const Center(child: Text('لا توجد بلاغات'));
          }
          return ListView(
            padding: const EdgeInsets.all(12),
            children: snapshot.data!.docs.map((doc) {
              final data = doc.data();
              final reelId = (data['reelId'] ?? '').toString();
              return FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                future: reelId.isEmpty
                    ? null
                    : FirebaseFirestore.instance
                        .collection('reels')
                        .doc(reelId)
                        .get(),
                builder: (context, reelSnapshot) {
                  final reelData = reelSnapshot.data?.data();
                  final reelTitle = (data['reelTitle'] ??
                          reelData?['title'] ??
                          'ريل غير متوفر')
                      .toString();
                  final details = (data['details'] ?? '').toString();
                  final status = (data['status'] ?? 'open').toString();
                  final statusLabel = const {
                        'open': 'جديد',
                        'reviewed': 'تمت المراجعة',
                        'dismissed': 'مرفوض',
                        'actioned': 'تم اتخاذ إجراء'
                      }[status] ??
                      status;
                  return Card(
                    margin: const EdgeInsets.only(bottom: 12),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            const Icon(Icons.flag_rounded, color: Colors.red),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(reelTitle,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16)),
                            ),
                            Chip(label: Text(statusLabel)),
                          ]),
                          const SizedBox(height: 8),
                          Text('سبب البلاغ: ${data['reason'] ?? 'غير محدد'}'),
                          if (details.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text('التوضيح: $details'),
                          ],
                          const SizedBox(height: 5),
                          SelectableText('معرّف الريل: $reelId',
                              style: Theme.of(context).textTheme.bodySmall),
                          const SizedBox(height: 10),
                          Row(children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: reelSnapshot.data?.exists == true
                                    ? () => Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                            builder: (_) => ReelsScreen(
                                                initialReelId: reelId),
                                          ),
                                        )
                                    : null,
                                icon: const Icon(Icons.play_circle_rounded),
                                label: const Text('عرض الريل ومراجعته'),
                              ),
                            ),
                            PopupMenuButton<String>(
                              tooltip: 'تغيير حالة البلاغ',
                              onSelected: (value) async {
                                try {
                                  await doc.reference.update({
                                    'status': value,
                                    'resolvedAt': FieldValue.serverTimestamp(),
                                  });
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        backgroundColor: Color(0xFF16A34A),
                                        content:
                                            Text('تم تحديث حالة البلاغ بنجاح.'),
                                      ),
                                    );
                                  }
                                } catch (_) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        backgroundColor: Color(0xFFDC2626),
                                        content: Text('تعذر تحديث حالة البلاغ.'),
                                      ),
                                    );
                                  }
                                }
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(
                                    value: 'reviewed',
                                    child: Text('تمت المراجعة')),
                                PopupMenuItem(
                                    value: 'dismissed',
                                    child: Text('رفض البلاغ')),
                                PopupMenuItem(
                                    value: 'actioned',
                                    child: Text('تم اتخاذ إجراء')),
                              ],
                            ),
                          ]),
                        ],
                      ),
                    ),
                  );
                },
              );
            }).toList(),
          );
        },
      );
}

class _ReelsSettings extends StatefulWidget {
  const _ReelsSettings();
  @override
  State<_ReelsSettings> createState() => _ReelsSettingsState();
}

class _ReelsSettingsState extends State<_ReelsSettings> {
  final _adminMaxMb =
      TextEditingController(text: '${ReelSettingsModel.defaultAdminMaxMb}');
  final _propertyMaxMb =
      TextEditingController(text: '${ReelSettingsModel.defaultPropertyMaxMb}');
  final _minSizeKb =
      TextEditingController(text: '${ReelSettingsModel.defaultMinSizeKb}');
  final _duration = TextEditingController(
      text: '${ReelSettingsModel.defaultMaxDurationSeconds}');
  final _preload =
      TextEditingController(text: '${ReelSettingsModel.defaultPreloadCount}');

  List<String> _extensions = List<String>.from(
    ReelSettingsModel.workerAllowedExtensions,
  );
  bool _uploadsEnabled = true;
  bool _autoplay = true;
  bool _defaultMuted = false;
  bool _reports = true;
  bool _loaded = false;
  bool _saving = false;
  bool _cleaningOrphans = false;
  Map<String, dynamic>? _cleanupResult;
  String? _cleanupError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _adminMaxMb.dispose();
    _propertyMaxMb.dispose();
    _minSizeKb.dispose();
    _duration.dispose();
    _preload.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final settings = await ReelService.instance.getSettings(forceRefresh: true);
    _adminMaxMb.text = '${settings.adminMaxSizeMb}';
    _propertyMaxMb.text = '${settings.propertyMaxSizeMb}';
    _minSizeKb.text = '${settings.minSizeKb}';
    _duration.text = '${settings.maxDurationSeconds}';
    _preload.text = '${settings.preloadCount}';
    if (mounted) {
      setState(() {
        _extensions = List<String>.from(settings.allowedExtensions);
        _uploadsEnabled = settings.uploadsEnabled;
        _autoplay = settings.autoplay;
        _defaultMuted = settings.defaultMuted;
        _reports = settings.reportsEnabled;
        _loaded = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const Center(child: CircularProgressIndicator());
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final borderColor = isDark ? Colors.white12 : AppTheme.lightBorderColor;

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Material(
          color: cs.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: borderColor),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.cloud_upload_outlined,
                        size: 18, color: AppTheme.primaryColor),
                    const SizedBox(width: 8),
                    Text(
                      'حدود رفع الفيديو والصيغ',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                        color: cs.onSurface,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'سقف الخادم (Cloudflare R2): ${ReelSettingsModel.workerPropertyMaxMb} MB لفيديو العقار، و${ReelSettingsModel.workerAdminMaxMb} MB لفيديو الإدارة.',
                  style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                ),
                const Divider(height: 18),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _uploadsEnabled,
                  onChanged: _saving
                      ? null
                      : (v) => setState(() => _uploadsEnabled = v),
                  title: const Text('تفعيل رفع الفيديوهات',
                      style: TextStyle(fontSize: 13.5)),
                  subtitle: Text(
                    'إيقاف هذا الخيار يمنع رفع فيديوهات جديدة دون التأثير على الفيديوهات المنشورة',
                    style:
                        TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _propertyMaxMb,
                  enabled: !_saving,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    isDense: true,
                    labelText: 'الحد الأقصى لفيديو العقار (MB)',
                    helperText:
                        'المسموح: 1 إلى ${ReelSettingsModel.workerPropertyMaxMb} MB',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _adminMaxMb,
                  enabled: !_saving,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    isDense: true,
                    labelText: 'الحد الأقصى لفيديو الريلز — الإدارة (MB)',
                    helperText:
                        'المسموح: 1 إلى ${ReelSettingsModel.workerAdminMaxMb} MB',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _minSizeKb,
                  enabled: !_saving,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    isDense: true,
                    labelText: 'الحد الأدنى لحجم الفيديو (KB)',
                    helperText: 'من 1 إلى 1024 KB لمنع الملفات الفارغة',
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'الصيغ المسموحة',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: cs.onSurface,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: ReelSettingsModel.workerAllowedExtensions.map((ext) {
                    final selected = _extensions.contains(ext);
                    return FilterChip(
                      label: Text(ext.toUpperCase()),
                      selected: selected,
                      onSelected: _saving
                          ? null
                          : (v) {
                              setState(() {
                                if (v && !_extensions.contains(ext)) {
                                  _extensions.add(ext);
                                } else if (!v && _extensions.length > 1) {
                                  _extensions.remove(ext);
                                }
                              });
                            },
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Material(
          color: cs.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: borderColor),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.tune_rounded,
                        size: 18, color: AppTheme.primaryColor),
                    const SizedBox(width: 8),
                    Text(
                      'إعدادات التشغيل والبلاغات',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                        color: cs.onSurface,
                      ),
                    ),
                  ],
                ),
                const Divider(height: 18),
                TextField(
                  controller: _duration,
                  enabled: !_saving,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    isDense: true,
                    labelText: 'المدة القصوى بالثواني (5 - 300)',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _preload,
                  enabled: !_saving,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    isDense: true,
                    labelText: 'عدد الفيديوهات المحملة مسبقاً (1 - 5)',
                  ),
                ),
                const SizedBox(height: 6),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _autoplay,
                  onChanged:
                      _saving ? null : (v) => setState(() => _autoplay = v),
                  title: const Text('التشغيل التلقائي',
                      style: TextStyle(fontSize: 13.5)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _defaultMuted,
                  onChanged:
                      _saving ? null : (v) => setState(() => _defaultMuted = v),
                  title: const Text('كتم الصوت افتراضياً',
                      style: TextStyle(fontSize: 13.5)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _reports,
                  onChanged:
                      _saving ? null : (v) => setState(() => _reports = v),
                  title: const Text('تفعيل البلاغات',
                      style: TextStyle(fontSize: 13.5)),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        ElevatedButton.icon(
          key: const Key('reels_settings_save_btn'),
          onPressed: _saving ? null : _save,
          style: ElevatedButton.styleFrom(
            minimumSize: const Size(double.infinity, 44),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          icon: _saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.save_rounded, size: 18),
          label: Text(_saving ? 'جارٍ الحفظ...' : 'حفظ الإعدادات'),
        ),
        const SizedBox(height: 14),
        Material(
          color: cs.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: borderColor),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.cleaning_services_rounded,
                        size: 18, color: AppTheme.primaryColor),
                    const SizedBox(width: 8),
                    Text(
                      'صيانة وتنظيف ملفات الفيديو اليتيمة (R2)',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                        color: cs.onSurface,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'يفحص جلسات الرفع المنتهية غير المرتبطة بأي عقار أو ريل في Firestore ويحذف الملفات اليتيمة من R2 فقط (يتطلب صلاحية الإدارة على الخادم).',
                  style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  key: const Key('reels_cleanup_orphans_btn'),
                  onPressed: _cleaningOrphans || _saving ? null : _runCleanup,
                  icon: _cleaningOrphans
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.delete_sweep_rounded, size: 18),
                  label: Text(
                    _cleaningOrphans
                        ? 'جارٍ فحص وتنظيف الملفات...'
                        : 'تشغيل تنظيف الملفات اليتيمة',
                  ),
                ),
                if (_cleanupError != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _cleanupError!,
                    key: const Key('reels_cleanup_error_text'),
                    style: const TextStyle(
                      color: Color(0xFFDC2626),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                if (_cleanupResult != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    key: const Key('reels_cleanup_result_box'),
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppTheme.primaryColor.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: AppTheme.primaryColor.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Text(
                      'نتيجة التنظيف: المفحوص ${_cleanupResult!['scanned'] ?? 0} • المحذوف ${_cleanupResult!['deleted'] ?? 0} • المحتفظ به ${_cleanupResult!['retained'] ?? 0} • الجلسات النشطة ${_cleanupResult!['activeSkipped'] ?? 0} • الأخطاء ${_cleanupResult!['errors'] ?? 0}',
                      style: TextStyle(
                        fontSize: 12,
                        color: cs.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _runCleanup() async {
    if (_cleaningOrphans) return;
    setState(() {
      _cleaningOrphans = true;
      _cleanupError = null;
    });
    try {
      final res = await ReelService.instance.cleanupOrphanedVideos();
      if (!mounted) return;
      setState(() => _cleanupResult = res);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFF16A34A),
          content: Text(
            'اكتمل فحص ${res['scanned'] ?? 0} عنصراً وحذف ${res['deleted'] ?? 0} ملفاً يتيماً.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _cleanupError = 'تعذر تنفيذ التنظيف: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFFDC2626),
          content: Text('تعذر تنفيذ تنظيف الملفات اليتيمة: $e'),
        ),
      );
    } finally {
      if (mounted) setState(() => _cleaningOrphans = false);
    }
  }

  Future<void> _save() async {
    final validationError = ReelSettingsModel.validateAdminForm(
      adminMaxMbText: _adminMaxMb.text,
      propertyMaxMbText: _propertyMaxMb.text,
      minSizeKbText: _minSizeKb.text,
      maxDurationText: _duration.text,
      preloadCountText: _preload.text,
      allowedExtensions: _extensions,
    );
    if (validationError != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        backgroundColor: const Color(0xFFDC2626),
        content: Text(validationError),
      ));
      return;
    }

    setState(() => _saving = true);
    try {
      final saved = await ReelService.instance.saveSettings(
        ReelSettingsModel(
          adminMaxSizeMb: int.parse(_adminMaxMb.text.trim()),
          propertyMaxSizeMb: int.parse(_propertyMaxMb.text.trim()),
          minSizeKb: int.parse(_minSizeKb.text.trim()),
          maxDurationSeconds: int.parse(_duration.text.trim()),
          preloadCount: int.parse(_preload.text.trim()),
          autoplay: _autoplay,
          defaultMuted: _defaultMuted,
          reportsEnabled: _reports,
          uploadsEnabled: _uploadsEnabled,
          allowedExtensions: List<String>.from(_extensions),
        ),
      );
      if (!mounted) return;
      _adminMaxMb.text = '${saved.adminMaxSizeMb}';
      _propertyMaxMb.text = '${saved.propertyMaxSizeMb}';
      _minSizeKb.text = '${saved.minSizeKb}';
      _duration.text = '${saved.maxDurationSeconds}';
      _preload.text = '${saved.preloadCount}';
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        backgroundColor: Color(0xFF16A34A),
        content: Text('تم حفظ إعدادات الريلز وتطبيقها بنجاح.'),
      ));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        backgroundColor: const Color(0xFFDC2626),
        content: Text('تعذر حفظ إعدادات الريلز: $e'),
      ));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}
