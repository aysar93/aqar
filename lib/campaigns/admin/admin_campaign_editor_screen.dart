import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../theme/app_theme.dart';
import '../models/campaign_model.dart';
import '../services/campaign_service.dart';
import '../widgets/interactive_story_campaign_card.dart';

/// Full No-Code Admin Campaign & Story Editor with drag-and-drop slides and live preview.
class AdminCampaignEditorScreen extends StatefulWidget {
  const AdminCampaignEditorScreen({
    super.key,
    this.existing,
    this.initialTemplate,
    this.service,
  });

  final CampaignModel? existing;
  final CampaignModel? initialTemplate;
  final CampaignService? service;

  static bool isValidHttpsImageUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return false;
    final uri = Uri.tryParse(trimmed);
    return uri != null &&
        uri.scheme.toLowerCase() == 'https' &&
        uri.host.trim().isNotEmpty;
  }

  @override
  State<AdminCampaignEditorScreen> createState() =>
      _AdminCampaignEditorScreenState();
}

class _AdminCampaignEditorScreenState extends State<AdminCampaignEditorScreen> {
  static const Color _navy = Color(0xFF0F172A);
  static const Color _gold = Color(0xFFC5A16B);

  late final CampaignService _service;
  final _picker = ImagePicker();

  late final TextEditingController _internalNameCtrl;
  late final TextEditingController _customTypeCtrl;
  late final TextEditingController _eyebrowCtrl;
  late final TextEditingController _titleCtrl;
  late final TextEditingController _subtitleCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _ctaCtrl;
  late final TextEditingController _actionTargetCtrl;
  late final TextEditingController _regionCtrl;
  late final TextEditingController _priorityCtrl;
  late final TextEditingController _cooldownCtrl;
  late final TextEditingController _maxImpCtrl;

  late CampaignType _type;
  late CampaignStatus _status;
  late CampaignPlacement _placement;
  late CampaignAudience _audience;
  late CampaignActionType _actionType;
  late CampaignThemePreset _themePreset;
  late CampaignPlaybackConfig _playback;
  late List<CampaignSlide> _slides;
  String _coverImageUrl = '';
  DateTime? _startAt;
  DateTime? _endAt;

  bool _saving = false;
  bool _uploading = false;

  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? CampaignService();
    final seed = widget.existing ??
        widget.initialTemplate ??
        const CampaignModel(
          id: '',
          internalName: '',
          type: CampaignType.appGuidance,
          title: '',
          ctaText: 'اكتشف الآن',
        );

    _internalNameCtrl = TextEditingController(text: seed.internalName);
    _customTypeCtrl = TextEditingController(text: seed.customTypeLabel);
    _eyebrowCtrl = TextEditingController(text: seed.eyebrow);
    _titleCtrl = TextEditingController(text: seed.title);
    _subtitleCtrl = TextEditingController(text: seed.subtitle);
    _descCtrl = TextEditingController(text: seed.description);
    _ctaCtrl = TextEditingController(text: seed.ctaText);
    _actionTargetCtrl = TextEditingController(text: seed.actionTarget);
    _regionCtrl = TextEditingController(text: seed.targetRegion);
    _priorityCtrl = TextEditingController(text: seed.priority.toString());
    _cooldownCtrl = TextEditingController(text: seed.cooldownHours.toString());
    _maxImpCtrl =
        TextEditingController(text: seed.maxImpressionsPerUser.toString());

    _type = seed.type;
    _status = seed.status;
    _placement = seed.placement;
    _audience = seed.audience;
    _actionType = seed.actionType;
    _themePreset = seed.themePreset;
    _playback = seed.playback;
    _slides = List<CampaignSlide>.from(seed.slides);
    _coverImageUrl = seed.coverImageUrl;
    _startAt = seed.startAt;
    _endAt = seed.endAt;
  }

  @override
  void dispose() {
    _internalNameCtrl.dispose();
    _customTypeCtrl.dispose();
    _eyebrowCtrl.dispose();
    _titleCtrl.dispose();
    _subtitleCtrl.dispose();
    _descCtrl.dispose();
    _ctaCtrl.dispose();
    _actionTargetCtrl.dispose();
    _regionCtrl.dispose();
    _priorityCtrl.dispose();
    _cooldownCtrl.dispose();
    _maxImpCtrl.dispose();
    super.dispose();
  }

  CampaignModel _buildDraft({CampaignStatus? overrideStatus}) {
    final effectiveCover = _coverImageUrl.trim().isNotEmpty
        ? _coverImageUrl.trim()
        : (_slides.isNotEmpty ? _slides.first.mediaUrl : '');
    return CampaignModel(
      id: widget.existing?.id ?? 'preview_draft',
      internalName: _internalNameCtrl.text.trim(),
      type: _type,
      customTypeLabel: _customTypeCtrl.text.trim(),
      eyebrow: _eyebrowCtrl.text.trim(),
      title: _titleCtrl.text.trim(),
      subtitle: _subtitleCtrl.text.trim(),
      description: _descCtrl.text.trim(),
      ctaText: _ctaCtrl.text.trim().isEmpty
          ? 'اكتشف الآن'
          : _ctaCtrl.text.trim(),
      coverImageUrl: effectiveCover,
      themePreset: _themePreset,
      status: overrideStatus ?? _status,
      placement: _placement,
      audience: _audience,
      targetRegion: _regionCtrl.text.trim(),
      priority: int.tryParse(_priorityCtrl.text.trim()) ?? 10,
      actionType: _actionType,
      actionTarget: _actionTargetCtrl.text.trim(),
      slides: _slides,
      playback: _playback,
      startAt: _startAt,
      endAt: _endAt,
      cooldownHours: int.tryParse(_cooldownCtrl.text.trim()) ?? 0,
      maxImpressionsPerUser: int.tryParse(_maxImpCtrl.text.trim()) ?? 0,
      impressionsCount: widget.existing?.impressionsCount ?? 0,
      opensCount: widget.existing?.opensCount ?? 0,
      clicksCount: widget.existing?.clicksCount ?? 0,
      submissionsCount: widget.existing?.submissionsCount ?? 0,
    );
  }

  Future<void> _pickAndUploadMultipleImages() async {
    final tempFiles = <File>[];
    try {
      final pickedList = await _picker.pickMultiImage(
        imageQuality: 85,
        maxWidth: 1600,
      );
      if (pickedList.isEmpty) return;
      setState(() => _uploading = true);
      final newSlides = <CampaignSlide>[];
      var seq = 0;
      for (final xfile in pickedList) {
        final f = File(xfile.path);
        tempFiles.add(f);
        final url = await _service.uploadCampaignImage(f);
        if (!mounted) return;
        newSlides.add(
          CampaignSlide(
            id: 'slide_${DateTime.now().millisecondsSinceEpoch}_${seq++}',
            mediaType: CampaignMediaType.image,
            mediaUrl: url,
            durationSeconds: _playback.defaultImageDurationSeconds,
          ),
        );
      }
      if (!mounted) return;
      setState(() {
        _slides.addAll(newSlides);
        if (_coverImageUrl.isEmpty && newSlides.isNotEmpty) {
          _coverImageUrl = newSlides.first.mediaUrl;
        }
        // Grouped multi-image stories play sequentially one image at a time
        if (_slides.length > 1) {
          _playback = _playback.copyWith(tiltedCollage: false);
        }
      });
      _showMsg('تمت إضافة ${newSlides.length} صور ضمن نفس القصة الواحدة.');
    } catch (e) {
      if (!mounted) return;
      _showMsg('تعذّر رفع الصور المتعددة: $e', isError: true);
    } finally {
      for (final f in tempFiles) {
        try {
          if (await f.exists()) await f.delete();
        } catch (_) {}
      }
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _pickAndUploadImage({int? replaceIndex}) async {
    File? pickedTempFile;
    try {
      final picked = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
        maxWidth: 1600,
      );
      if (picked == null) return;
      pickedTempFile = File(picked.path);
      setState(() => _uploading = true);
      final url = await _service.uploadCampaignImage(pickedTempFile);
      if (!mounted) return;
      setState(() {
        if (replaceIndex != null && replaceIndex < _slides.length) {
          _slides[replaceIndex] = _slides[replaceIndex].copyWith(
            mediaType: CampaignMediaType.image,
            mediaUrl: url,
          );
        } else {
          _slides.add(
            CampaignSlide(
              id: 'slide_${DateTime.now().millisecondsSinceEpoch}',
              mediaType: CampaignMediaType.image,
              mediaUrl: url,
              durationSeconds: _playback.defaultImageDurationSeconds,
            ),
          );
        }
        if (_coverImageUrl.isEmpty) _coverImageUrl = url;
      });
    } catch (e) {
      if (!mounted) return;
      _showMsg('تعذّر رفع الصورة: $e', isError: true);
    } finally {
      try {
        if (pickedTempFile != null && await pickedTempFile.exists()) {
          await pickedTempFile.delete();
        }
      } catch (_) {}
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _pickAndUploadVideo({int? replaceIndex}) async {
    File? pickedTempFile;
    try {
      final picked = await _picker.pickVideo(
        source: ImageSource.gallery,
        maxDuration: Duration(seconds: _playback.maxVideoDurationSeconds),
      );
      if (picked == null) return;
      pickedTempFile = File(picked.path);
      setState(() => _uploading = true);
      final key = widget.existing?.id.isNotEmpty == true
          ? widget.existing!.id
          : 'draft_${DateTime.now().millisecondsSinceEpoch}';
      final url = await _service.uploadCampaignVideo(
        pickedTempFile,
        campaignKey: key,
        maxDurationSeconds: _playback.maxVideoDurationSeconds,
      );
      if (!mounted) return;
      setState(() {
        if (replaceIndex != null && replaceIndex < _slides.length) {
          _slides[replaceIndex] = _slides[replaceIndex].copyWith(
            mediaType: CampaignMediaType.video,
            mediaUrl: url,
          );
        } else {
          _slides.add(
            CampaignSlide(
              id: 'slide_${DateTime.now().millisecondsSinceEpoch}',
              mediaType: CampaignMediaType.video,
              mediaUrl: url,
              durationSeconds: _playback.maxVideoDurationSeconds,
            ),
          );
        }
      });
    } catch (e) {
      if (!mounted) return;
      _showMsg('تعذّر رفع الفيديو: $e', isError: true);
    } finally {
      try {
        if (pickedTempFile != null && await pickedTempFile.exists()) {
          await pickedTempFile.delete();
        }
      } catch (_) {}
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _addSlideByUrlDialog() async {
    final urlCtrl = TextEditingController();
    final titleCtrl = TextEditingController();
    var mediaType = CampaignMediaType.image;
    var duration = _playback.defaultImageDurationSeconds;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text(
              'إضافة شريحة عبر رابط وسائط',
              style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w800),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SegmentedButton<CampaignMediaType>(
                    segments: const [
                      ButtonSegment(
                        value: CampaignMediaType.image,
                        label: Text('صورة', style: TextStyle(fontFamily: 'Cairo')),
                        icon: Icon(Icons.image_rounded),
                      ),
                      ButtonSegment(
                        value: CampaignMediaType.video,
                        label: Text('فيديو', style: TextStyle(fontFamily: 'Cairo')),
                        icon: Icon(Icons.videocam_rounded),
                      ),
                    ],
                    selected: {mediaType},
                    onSelectionChanged: (s) =>
                        setDlg(() => mediaType = s.first),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: urlCtrl,
                    decoration: const InputDecoration(
                      labelText: 'رابط الصورة أو الفيديو (HTTPS)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: titleCtrl,
                    decoration: const InputDecoration(
                      labelText: 'عنوان خاص بهذه الشريحة (اختياري)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const Text(
                        'مدة العرض (ثانية):',
                        style: TextStyle(fontFamily: 'Cairo'),
                      ),
                      Expanded(
                        child: Slider(
                          value: duration.clamp(2, 30).toDouble(),
                          min: 2,
                          max: 30,
                          divisions: 28,
                          label: '$duration ث',
                          onChanged: (v) =>
                              setDlg(() => duration = v.round()),
                        ),
                      ),
                      Text('$duration ث'),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('إلغاء', style: TextStyle(fontFamily: 'Cairo')),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('إضافة', style: TextStyle(fontFamily: 'Cairo')),
              ),
            ],
          ),
        ),
      ),
    );

    if (confirmed == true) {
      final rawUrl = urlCtrl.text.trim();
      final uri = Uri.tryParse(rawUrl);
      if (rawUrl.isEmpty ||
          uri == null ||
          uri.scheme != 'https' ||
          uri.host.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              backgroundColor: Color(0xFFDC2626),
              content: Text(
                'الرابط غير صالح؛ يرجى إدخال رابط يبدأ بـ https://',
                style: TextStyle(fontFamily: 'Cairo'),
              ),
            ),
          );
        }
      } else {
        setState(() {
          _slides.add(
            CampaignSlide(
              id: 'slide_${DateTime.now().millisecondsSinceEpoch}',
              mediaType: mediaType,
              mediaUrl: rawUrl,
              title: titleCtrl.text.trim(),
              durationSeconds: duration,
            ),
          );
          if (_coverImageUrl.isEmpty && mediaType == CampaignMediaType.image) {
            _coverImageUrl = rawUrl;
          }
        });
      }
    }
    urlCtrl.dispose();
    titleCtrl.dispose();
  }

  Future<void> _editSlideMetadata(int index) async {
    final slide = _slides[index];
    final updated = await showDialog<CampaignSlide>(
      context: context,
      builder: (_) => _SlideMetadataDialog(
        slide: slide,
        picker: _picker,
        service: _service,
      ),
    );
    if (updated != null && mounted) {
      setState(() => _slides[index] = updated);
    }
  }

  Future<void> _pickDateTime({required bool isStart}) async {
    final now = DateTime.now();
    final initial = (isStart ? _startAt : _endAt) ?? now;
    final defaultMin = now.subtract(const Duration(days: 30));
    final firstDate = initial.isBefore(defaultMin) ? initial : defaultMin;
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: firstDate,
      lastDate: now.add(const Duration(days: 730)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (!mounted) return;
    final combined = DateTime(
      date.year,
      date.month,
      date.day,
      time?.hour ?? 0,
      time?.minute ?? 0,
    );
    setState(() {
      if (isStart) {
        _startAt = combined;
      } else {
        _endAt = combined;
      }
    });
  }

  void _openLivePreview() {
    final draft = _buildDraft(overrideStatus: CampaignStatus.published);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Container(
          decoration: BoxDecoration(
            color: Theme.of(ctx).scaffoldBackgroundColor,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          padding: const EdgeInsets.fromLTRB(8, 12, 8, 24),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 14),
                      child: Text(
                        'معاينة حية كما ستظهر للمستخدم',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                InteractiveStoryCampaignCard(
                  campaign: draft,
                  isPreview: true,
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: () => Navigator.pop(ctx),
                  icon: const Icon(Icons.edit_rounded),
                  label: const Text(
                    'العودة للتعديل دون فقدان البيانات',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _save({required CampaignStatus targetStatus}) async {
    final draft = _buildDraft(overrideStatus: targetStatus);
    if (targetStatus == CampaignStatus.published ||
        targetStatus == CampaignStatus.scheduled) {
      final errors = draft.validateForPublish();
      if (errors.isNotEmpty) {
        _showMsg(errors.first, isError: true);
        return;
      }
    } else if (draft.internalName.trim().isEmpty) {
      _showMsg('يرجى إدخال اسم داخلي للحملة قبل الحفظ.', isError: true);
      return;
    }

    setState(() => _saving = true);
    try {
      if (_isEdit) {
        await _service.updateCampaign(draft);
      } else {
        await _service.createCampaign(draft);
      }
      if (!mounted) return;
      _showMsg(
        targetStatus == CampaignStatus.published
            ? 'تم نشر الحملة بنجاح.'
            : 'تم حفظ الحملة بنجاح.',
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      _showMsg('تعذّر حفظ الحملة: $e', isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showMsg(String msg, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: isError ? const Color(0xFFDC2626) : const Color(0xFF16A34A),
        content: Text(msg, style: const TextStyle(fontFamily: 'Cairo')),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: _navy,
          foregroundColor: Colors.white,
          toolbarHeight: 52,
          title: Text(
            _isEdit ? 'تعديل الحملة' : 'إنشاء قصة / حملة جديدة',
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.w700,
              fontSize: 15.5,
            ),
          ),
          actions: [
            TextButton.icon(
              key: const Key('editor_preview_btn'),
              onPressed: _openLivePreview,
              icon: const Icon(Icons.visibility_rounded, color: _gold, size: 18),
              label: const Text(
                'معاينة',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  color: _gold,
                  fontWeight: FontWeight.w700,
                  fontSize: 12.5,
                ),
              ),
            ),
          ],
        ),
        body: Theme(
          data: _compactEditorTheme(context),
          child: ListView(
          key: const Key('admin_campaign_editor_list'),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 112),
          children: [
            _sectionCard(
              title: '1. المعلومات الأساسية',
              children: [
                TextField(
                  controller: _internalNameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'الاسم الداخلي للحملة (للإدارة فقط)',
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<CampaignType>(
                  initialValue: _type,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'نوع الحملة'),
                  items: CampaignType.values
                      .map(
                        (t) => DropdownMenuItem(
                          value: t,
                          child: Text(
                            t.labelAr,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontFamily: 'Cairo'),
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _type = v);
                  },
                ),
                if (_type == CampaignType.custom) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: _customTypeCtrl,
                    decoration: const InputDecoration(
                      labelText: 'تسمية النوع المخصص',
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                TextField(
                  controller: _eyebrowCtrl,
                  decoration: const InputDecoration(
                    labelText: 'وسم علوي مختصر (مثل: دعوة رسمية / عرض حصري)',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _titleCtrl,
                  decoration: const InputDecoration(
                    labelText: 'عنوان العرض الرئيسي',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _subtitleCtrl,
                  decoration: const InputDecoration(
                    labelText: 'العنوان الفرعي / وصف قصير',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _descCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'وصف تفصيلي (اختياري)',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _sectionCard(
              title: '2. الوسائط والشرائح',
              children: [
                Container(
                  width: double.infinity,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: _gold.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: _gold.withValues(alpha: 0.35)),
                  ),
                  child: const Text(
                    'الامتدادات والحدود المسموحة: صور JPG / PNG / WEBP حتى 10MB • فيديو MP4 حتى 50MB. اسحب الشرائح لإعادة الترتيب.',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 11.5,
                      height: 1.4,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ElevatedButton.icon(
                      onPressed: _uploading ? null : _pickAndUploadImage,
                      icon: const Icon(Icons.add_photo_alternate_rounded,
                          size: 18),
                      label: const Text('رفع صورة',
                          style: TextStyle(fontFamily: 'Cairo', fontSize: 12.5)),
                    ),
                    ElevatedButton.icon(
                      onPressed:
                          _uploading ? null : _pickAndUploadMultipleImages,
                      icon: const Icon(Icons.collections_rounded, size: 18),
                      label: const Text('رفع عدة صور (قصة واحدة)',
                          style: TextStyle(fontFamily: 'Cairo', fontSize: 12.5)),
                    ),
                    ElevatedButton.icon(
                      onPressed: _uploading ? null : _pickAndUploadVideo,
                      icon: const Icon(Icons.video_call_rounded, size: 18),
                      label: const Text('رفع فيديو MP4',
                          style: TextStyle(fontFamily: 'Cairo', fontSize: 12.5)),
                    ),
                    OutlinedButton.icon(
                      onPressed: _uploading ? null : _addSlideByUrlDialog,
                      icon: const Icon(Icons.link_rounded, size: 18),
                      label: const Text('إضافة عبر رابط',
                          style: TextStyle(fontFamily: 'Cairo', fontSize: 12.5)),
                    ),
                  ],
                ),
                if (_uploading) ...[
                  const SizedBox(height: 10),
                  const LinearProgressIndicator(),
                ],
                const SizedBox(height: 12),
                if (_slides.isEmpty)
                  const Text(
                    'لا توجد شرائح بعد. أضف صورة أو عدة صور (للعرض المائل) أو مقطع فيديو.',
                    style: TextStyle(fontFamily: 'Cairo', color: Colors.grey),
                  )
                else
                  ReorderableListView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: _slides.length,
                    onReorderItem: (oldIndex, newIndex) {
                      setState(() {
                        final item = _slides.removeAt(oldIndex);
                        _slides.insert(newIndex, item);
                      });
                    },
                    itemBuilder: (context, index) {
                      final slide = _slides[index];
                      return Card(
                        key: ValueKey<String>(slide.id),
                        margin: const EdgeInsets.only(bottom: 10),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    width: 40,
                                    height: 40,
                                    decoration: BoxDecoration(
                                      color: _gold.withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Icon(
                                      slide.mediaType == CampaignMediaType.video
                                          ? Icons.videocam_rounded
                                          : Icons.image_rounded,
                                      color: _gold,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          slide.title?.isNotEmpty == true
                                              ? slide.title!
                                              : 'شريحة ${index + 1} (${slide.mediaType.labelAr})',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontFamily: 'Cairo',
                                            fontWeight: FontWeight.w700,
                                            fontSize: 13.5,
                                          ),
                                        ),
                                        Text(
                                          'النوع: ${slide.mediaType.labelAr} • المدة: ${slide.durationSeconds} ثانية'
                                          '${(slide.thumbnailUrl?.isNotEmpty == true) ? ' • مصغّرة' : ''}'
                                          '${slide.extraImageUrls.isNotEmpty ? ' • +${slide.extraImageUrls.length} صور' : ''}',
                                          style: const TextStyle(
                                            fontFamily: 'Cairo',
                                            fontSize: 11.5,
                                            color: Colors.grey,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const Icon(Icons.drag_handle_rounded),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  OutlinedButton.icon(
                                    onPressed: _uploading
                                        ? null
                                        : () => slide.mediaType ==
                                                CampaignMediaType.video
                                            ? _pickAndUploadVideo(
                                                replaceIndex: index)
                                            : _pickAndUploadImage(
                                                replaceIndex: index),
                                    icon: const Icon(Icons.swap_horiz_rounded,
                                        size: 16),
                                    label: const Text('استبدال',
                                        style: TextStyle(
                                            fontFamily: 'Cairo', fontSize: 12)),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: () => _editSlideMetadata(index),
                                    icon: const Icon(Icons.edit_note_rounded,
                                        size: 16),
                                    label: const Text('النص والمدة',
                                        style: TextStyle(
                                            fontFamily: 'Cairo', fontSize: 12)),
                                  ),
                                  OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: const Color(0xFFDC2626),
                                    ),
                                    onPressed: () => setState(() {
                                      final removed = _slides.removeAt(index);
                                      if (_coverImageUrl == removed.mediaUrl) {
                                        final nextImg = _slides.where((s) =>
                                            s.mediaType ==
                                                CampaignMediaType.image &&
                                            s.mediaUrl.isNotEmpty);
                                        _coverImageUrl = nextImg.isNotEmpty
                                            ? nextImg.first.mediaUrl
                                            : '';
                                      }
                                    }),
                                    icon: const Icon(
                                        Icons.delete_outline_rounded,
                                        size: 16),
                                    label: const Text('حذف',
                                        style: TextStyle(
                                            fontFamily: 'Cairo', fontSize: 12)),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),
            const SizedBox(height: 14),
            _sectionCard(
              title: '3. طريقة العرض والهوية البصرية',
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: CampaignThemePreset.values.map((preset) {
                    final selected = _themePreset == preset;
                    return GestureDetector(
                      onTap: () => setState(() => _themePreset = preset),
                      child: Container(
                        width: 96,
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(colors: preset.gradientColors),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: selected ? _gold : Colors.white24,
                            width: selected ? 2.5 : 1,
                          ),
                        ),
                        child: Column(
                          children: [
                            Icon(
                              selected
                                  ? Icons.check_circle_rounded
                                  : Icons.palette_outlined,
                              color: preset.accentColor,
                              size: 20,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              preset.labelAr,
                              maxLines: 2,
                              textAlign: TextAlign.center,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 10.5,
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 10),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('انتقال تلقائي بين الشرائح',
                      style: TextStyle(fontFamily: 'Cairo')),
                  value: _playback.autoAdvance,
                  onChanged: (v) => setState(
                    () => _playback = _playback.copyWith(autoAdvance: v),
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('عرض الصور بأسلوب الكولاج المائل',
                      style: TextStyle(fontFamily: 'Cairo')),
                  value: _playback.tiltedCollage,
                  onChanged: (v) => setState(
                    () => _playback = _playback.copyWith(tiltedCollage: v),
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('إظهار شريط التقدم العلوي',
                      style: TextStyle(fontFamily: 'Cairo')),
                  value: _playback.showProgressBar,
                  onChanged: (v) => setState(
                    () => _playback = _playback.copyWith(showProgressBar: v),
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('السماح للمستخدم بإغلاق القصة',
                      style: TextStyle(fontFamily: 'Cairo')),
                  value: _playback.allowDismiss,
                  onChanged: (v) => setState(
                    () => _playback = _playback.copyWith(allowDismiss: v),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _sectionCard(
              title: '4. مكان ظهور الحملة',
              children: [
                DropdownButtonFormField<CampaignPlacement>(
                  initialValue: _placement,
                  isExpanded: true,
                  decoration:
                      const InputDecoration(labelText: 'مكان الظهور في التطبيق'),
                  items: CampaignPlacement.values
                      .map(
                        (p) => DropdownMenuItem(
                          value: p,
                          child: Text(
                            p.labelAr,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontFamily: 'Cairo'),
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _placement = v);
                  },
                ),
              ],
            ),
            const SizedBox(height: 14),
            _sectionCard(
              title: '5. الاستهداف وحدود التكرار',
              children: [
                DropdownButtonFormField<CampaignAudience>(
                  initialValue: _audience,
                  isExpanded: true,
                  decoration:
                      const InputDecoration(labelText: 'الجمهور المستهدف'),
                  items: CampaignAudience.values
                      .map(
                        (a) => DropdownMenuItem(
                          value: a,
                          child: Text(
                            a.labelAr,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontFamily: 'Cairo'),
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _audience = v);
                  },
                ),
                const SizedBox(height: 12),
                _responsivePair(
                  first: TextField(
                    controller: _priorityCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'الأولوية (الأقل أولاً)',
                    ),
                  ),
                  second: TextField(
                    controller: _regionCtrl,
                    decoration: const InputDecoration(
                      labelText: 'المنطقة / المحافظة (اختياري)',
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                _responsivePair(
                  first: TextField(
                    controller: _cooldownCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'فترة التهدئة (ساعات)',
                    ),
                  ),
                  second: TextField(
                    controller: _maxImpCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'حد الظهور للمستخدم (0 = مفتوح)',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _sectionCard(
              title: '6. الجدولة الزمنية',
              children: [
                _responsivePair(
                  first: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => _pickDateTime(isStart: true),
                          icon: const Icon(Icons.calendar_today_rounded,
                              size: 16),
                          label: Text(
                            _startAt == null
                                ? 'تاريخ البداية (فوري)'
                                : '${_startAt!.year}-${_startAt!.month.toString().padLeft(2, '0')}-${_startAt!.day.toString().padLeft(2, '0')}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontFamily: 'Cairo', fontSize: 12),
                          ),
                        ),
                      ),
                      if (_startAt != null)
                        IconButton(
                          tooltip: 'مسح تاريخ البداية',
                          icon: const Icon(Icons.close_rounded, size: 18),
                          onPressed: () => setState(() => _startAt = null),
                        ),
                    ],
                  ),
                  second: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => _pickDateTime(isStart: false),
                          icon: const Icon(Icons.event_rounded, size: 16),
                          label: Text(
                            _endAt == null
                                ? 'تاريخ النهاية (مفتوح)'
                                : '${_endAt!.year}-${_endAt!.month.toString().padLeft(2, '0')}-${_endAt!.day.toString().padLeft(2, '0')}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontFamily: 'Cairo', fontSize: 12),
                          ),
                        ),
                      ),
                      if (_endAt != null)
                        IconButton(
                          tooltip: 'مسح تاريخ النهاية',
                          icon: const Icon(Icons.close_rounded, size: 18),
                          onPressed: () => setState(() => _endAt = null),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _sectionCard(
              title: '7. الأزرار والإجراءات',
              children: [
                TextField(
                  controller: _ctaCtrl,
                  decoration: const InputDecoration(
                    labelText: 'نص الزر الرئيسي (مثل: انضم إلينا كمندوب)',
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<CampaignActionType>(
                  initialValue: _actionType,
                  isExpanded: true,
                  decoration:
                      const InputDecoration(labelText: 'إجراء الضغط على الزر'),
                  items: CampaignActionType.values
                      .map(
                        (a) => DropdownMenuItem(
                          value: a,
                          child: Text(
                            a.labelAr,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontFamily: 'Cairo'),
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _actionType = v);
                  },
                ),
                if (_actionType.needsTarget) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: _actionTargetCtrl,
                    decoration: InputDecoration(
                      labelText: _actionType.targetHint ?? 'الهدف المطلوب',
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            _sectionCard(
              title: '8. المعاينة والنشر',
              children: [
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _openLivePreview,
                    icon: const Icon(Icons.visibility_rounded, size: 17),
                    label: const Text(
                      'معاينة شكل القصة كما ستظهر للمستخدم',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
          ),
        ),
        bottomNavigationBar: SafeArea(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              border: Border(
                top: BorderSide(
                  color: isDark ? Colors.white12 : AppTheme.lightBorderColor,
                ),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.06),
                  blurRadius: 10,
                  offset: const Offset(0, -2),
                ),
              ],
            ),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _saving
                        ? null
                        : () => _save(
                              targetStatus: _status == CampaignStatus.paused
                                  ? CampaignStatus.paused
                                  : CampaignStatus.draft,
                            ),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 42),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11),
                      ),
                    ),
                    child: Text(
                      _status == CampaignStatus.paused
                          ? 'حفظ (متوقفة)'
                          : 'حفظ كمسودة',
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: ElevatedButton.icon(
                    onPressed: _saving
                        ? null
                        // Always store `published` with optional future `startAt` so
                        // `watchPublishedCampaigns()` & Firestore rules automatically
                        // activate scheduled campaigns when `startAt` arrives.
                        : () => _save(targetStatus: CampaignStatus.published),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _navy,
                      foregroundColor: _gold,
                      minimumSize: const Size(0, 42),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11),
                      ),
                    ),
                    icon: const Icon(Icons.publish_rounded, size: 17),
                    label: Text(
                      _saving
                          ? 'جارٍ الحفظ...'
                          : (_startAt != null &&
                                  _startAt!.isAfter(DateTime.now()))
                              ? 'جدولة ونشر'
                              : 'نشر الحملة',
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _responsivePair({required Widget first, required Widget second}) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 460) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              first,
              const SizedBox(height: 10),
              second,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: first),
            const SizedBox(width: 10),
            Expanded(child: second),
          ],
        );
      },
    );
  }

  ThemeData _compactEditorTheme(BuildContext context) {
    final base = Theme.of(context);
    final isDark = base.brightness == Brightness.dark;
    final borderColor = isDark ? Colors.white12 : AppTheme.lightBorderColor;
    final fillColor = isDark
        ? Colors.white.withValues(alpha: 0.04)
        : const Color(0xFFF8FAFC);
    return base.copyWith(
      textTheme: base.textTheme.copyWith(
        bodyLarge: base.textTheme.bodyLarge?.copyWith(
          fontFamily: 'Cairo',
          fontSize: 13.5,
        ),
        bodyMedium: base.textTheme.bodyMedium?.copyWith(
          fontFamily: 'Cairo',
          fontSize: 12.5,
        ),
      ),
      inputDecorationTheme: base.inputDecorationTheme.copyWith(
        isDense: true,
        filled: true,
        fillColor: fillColor,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        labelStyle: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 12.5,
          color: base.colorScheme.onSurfaceVariant,
        ),
        floatingLabelStyle: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: isDark ? _gold : _navy,
        ),
        hintStyle: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 12,
          color: base.colorScheme.onSurfaceVariant,
        ),
        helperStyle: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 11,
          color: base.colorScheme.onSurfaceVariant,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(11),
          borderSide: BorderSide(color: borderColor),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(11),
          borderSide: BorderSide(color: borderColor),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(11),
          borderSide: const BorderSide(color: _gold, width: 1.5),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          minimumSize: const Size(0, 38),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          textStyle: const TextStyle(
            fontFamily: 'Cairo',
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 38),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          textStyle: const TextStyle(
            fontFamily: 'Cairo',
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _sectionCard({required String title, required List<Widget> children}) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Material(
      color: theme.colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: isDark ? Colors.white12 : AppTheme.lightBorderColor,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 3,
                  height: 14,
                  decoration: BoxDecoration(
                    color: _gold,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
            const Divider(height: 14),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _SlideMetadataDialog extends StatefulWidget {
  const _SlideMetadataDialog({
    required this.slide,
    required this.picker,
    required this.service,
  });

  final CampaignSlide slide;
  final ImagePicker picker;
  final CampaignService service;

  @override
  State<_SlideMetadataDialog> createState() => _SlideMetadataDialogState();
}

class _SlideMetadataDialogState extends State<_SlideMetadataDialog> {
  static const Color _gold = Color(0xFFC5A16B);

  late final TextEditingController _titleCtrl;
  late final TextEditingController _subCtrl;
  late final TextEditingController _thumbCtrl;
  late final TextEditingController _extraUrlCtrl;
  late final List<String> _extras;
  late int _duration;
  String? _dialogError;
  bool _uploadingMedia = false;

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController(text: widget.slide.title ?? '');
    _subCtrl = TextEditingController(text: widget.slide.subtitle ?? '');
    _thumbCtrl = TextEditingController(text: widget.slide.thumbnailUrl ?? '');
    _extraUrlCtrl = TextEditingController();
    _extras = List<String>.from(
      widget.slide.extraImageUrls
          .where(AdminCampaignEditorScreen.isValidHttpsImageUrl),
    );
    _duration = widget.slide.durationSeconds;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _subCtrl.dispose();
    _thumbCtrl.dispose();
    _extraUrlCtrl.dispose();
    super.dispose();
  }

  Future<void> _uploadThumbnail() async {
    File? tmp;
    try {
      final picked = await widget.picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
        maxWidth: 1200,
      );
      if (picked == null) return;
      tmp = File(picked.path);
      if (!mounted) return;
      setState(() {
        _uploadingMedia = true;
        _dialogError = null;
      });
      final uploaded = await widget.service.uploadCampaignImage(tmp);
      if (!mounted) return;
      setState(() => _thumbCtrl.text = uploaded);
    } catch (e) {
      if (!mounted) return;
      setState(() => _dialogError = 'تعذّر رفع الصورة: $e');
    } finally {
      try {
        if (tmp != null && await tmp.exists()) {
          await tmp.delete();
        }
      } catch (_) {}
      if (mounted) setState(() => _uploadingMedia = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: const Text(
          'تخصيص الشريحة والصور الإضافية',
          style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w800),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 6),
              TextField(
                key: const Key('slide_meta_title_field'),
                controller: _titleCtrl,
                decoration: const InputDecoration(
                  labelText: 'عنوان خاص بهذه الشريحة (اختياري)',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('slide_meta_subtitle_field'),
                controller: _subCtrl,
                decoration: const InputDecoration(
                  labelText: 'وصف خاص بهذه الشريحة (اختياري)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('slide_meta_thumbnail_field'),
                controller: _thumbCtrl,
                onChanged: (_) => setState(() => _dialogError = null),
                decoration: InputDecoration(
                  labelText: 'رابط الصورة المصغرة thumbnailUrl (HTTPS)',
                  suffixIcon: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_thumbCtrl.text.trim().isNotEmpty)
                        IconButton(
                          tooltip: 'مسح الصورة المصغرة',
                          icon: const Icon(Icons.clear_rounded, size: 18),
                          onPressed: () => setState(() {
                            _thumbCtrl.clear();
                            _dialogError = null;
                          }),
                        ),
                      IconButton(
                        tooltip: 'رفع صورة مصغرة',
                        icon: const Icon(Icons.upload_file_rounded, size: 18),
                        onPressed: _uploadingMedia ? null : _uploadThumbnail,
                      ),
                    ],
                  ),
                ),
              ),
              if (AdminCampaignEditorScreen.isValidHttpsImageUrl(
                  _thumbCtrl.text)) ...[
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.network(
                    _thumbCtrl.text.trim(),
                    height: 76,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(
                      height: 54,
                      alignment: Alignment.center,
                      color: Colors.black12,
                      child: const Text(
                        'تعذر تحميل معاينة الصورة المصغرة',
                        style: TextStyle(fontFamily: 'Cairo', fontSize: 11),
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              const Text(
                'صور العرض الإضافية (extraImageUrls):',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.w700,
                  fontSize: 12.5,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('slide_meta_extra_url_field'),
                      controller: _extraUrlCtrl,
                      decoration: const InputDecoration(
                        labelText: 'رابط صورة إضافية (https://...)',
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton.filled(
                    key: const Key('slide_meta_add_extra_btn'),
                    tooltip: 'إضافة الرابط',
                    style: IconButton.styleFrom(
                      backgroundColor: _gold,
                      foregroundColor: const Color(0xFF0F172A),
                    ),
                    onPressed: _uploadingMedia
                        ? null
                        : () {
                            final raw = _extraUrlCtrl.text.trim();
                            if (!AdminCampaignEditorScreen
                                .isValidHttpsImageUrl(raw)) {
                              setState(() => _dialogError =
                                  'رابط الصورة الإضافية غير صالح؛ يجب أن يبدأ بـ https://');
                              return;
                            }
                            if (_extras.contains(raw)) {
                              setState(() =>
                                  _dialogError = 'تمت إضافة هذا الرابط مسبقاً');
                              return;
                            }
                            setState(() {
                              _extras.add(raw);
                              _extraUrlCtrl.clear();
                              _dialogError = null;
                            });
                          },
                    icon: const Icon(Icons.add_rounded, size: 18),
                  ),
                ],
              ),
              if (_extras.isNotEmpty) ...[
                const SizedBox(height: 8),
                ...List.generate(_extras.length, (i) {
                  final url = _extras[i];
                  return Container(
                    key: Key('slide_extra_item_$i'),
                    margin: const EdgeInsets.only(bottom: 6),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: _gold.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: Image.network(
                            url,
                            width: 38,
                            height: 38,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Container(
                              width: 38,
                              height: 38,
                              color: _gold.withValues(alpha: 0.14),
                              child: const Icon(
                                Icons.broken_image_outlined,
                                size: 18,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            url,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        ),
                        if (i > 0)
                          IconButton(
                            key: Key('slide_extra_up_$i'),
                            tooltip: 'تحريك للأعلى',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.arrow_upward_rounded,
                                size: 16),
                            onPressed: () => setState(() {
                              final moved = _extras.removeAt(i);
                              _extras.insert(i - 1, moved);
                            }),
                          ),
                        if (i < _extras.length - 1)
                          IconButton(
                            key: Key('slide_extra_down_$i'),
                            tooltip: 'تحريك للأسفل',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.arrow_downward_rounded,
                                size: 16),
                            onPressed: () => setState(() {
                              final moved = _extras.removeAt(i);
                              _extras.insert(i + 1, moved);
                            }),
                          ),
                        IconButton(
                          key: Key('slide_extra_delete_$i'),
                          tooltip: 'حذف',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.delete_outline_rounded,
                              size: 16, color: Color(0xFFDC2626)),
                          onPressed: () => setState(() => _extras.removeAt(i)),
                        ),
                      ],
                    ),
                  );
                }),
              ],
              if (_dialogError != null) ...[
                const SizedBox(height: 6),
                Text(
                  _dialogError!,
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 11.5,
                    color: Color(0xFFDC2626),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  const Text(
                    'المدة (ثانية):',
                    style: TextStyle(fontFamily: 'Cairo'),
                  ),
                  Expanded(
                    child: Slider(
                      value: _duration.clamp(2, 30).toDouble(),
                      min: 2,
                      max: 30,
                      divisions: 28,
                      label: '$_duration ث',
                      onChanged: (v) => setState(() => _duration = v.round()),
                    ),
                  ),
                  Text('$_duration ث'),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('إلغاء', style: TextStyle(fontFamily: 'Cairo')),
          ),
          ElevatedButton(
            key: const Key('slide_meta_save_btn'),
            onPressed: _uploadingMedia
                ? null
                : () {
                    final rawThumb = _thumbCtrl.text.trim();
                    if (rawThumb.isNotEmpty &&
                        !AdminCampaignEditorScreen.isValidHttpsImageUrl(
                            rawThumb)) {
                      setState(() => _dialogError =
                          'رابط الصورة المصغرة غير صالح؛ يجب أن يبدأ بـ https:// أو يترك فارغاً.');
                      return;
                    }
                    Navigator.pop(
                      context,
                      CampaignSlide(
                        id: widget.slide.id,
                        mediaType: widget.slide.mediaType,
                        mediaUrl: widget.slide.mediaUrl,
                        thumbnailUrl: rawThumb.isEmpty ? null : rawThumb,
                        title: _titleCtrl.text.trim(),
                        subtitle: _subCtrl.text.trim(),
                        extraImageUrls: List<String>.from(_extras),
                        durationSeconds: _duration,
                      ),
                    );
                  },
            child: const Text('حفظ', style: TextStyle(fontFamily: 'Cairo')),
          ),
        ],
      ),
    );
  }
}
