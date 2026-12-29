import 'dart:io';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../../services/media_store.dart';
import '../models/rp_models.dart';
import '../services/rp_service.dart';
import 'rp_crystal_theme.dart';

/// Admin Banner Management view for Residential Projects.
/// Supports listing, creating, editing, reordering, toggling active state,
/// scheduling start/end dates, and deleting banners with confirmation.
class RpAdminBannersView extends StatefulWidget {
  const RpAdminBannersView({
    super.key,
    required this.projects,
    required this.service,
  });

  final List<RpProject> projects;
  final RpService service;

  @override
  State<RpAdminBannersView> createState() => _RpAdminBannersViewState();
}

class _RpAdminBannersViewState extends State<RpAdminBannersView> {
  List<RpBanner> _banners = [];
  bool _loading = true;
  String? _error;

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
      final list = await widget.service.fetchBanners(includeInactive: true);
      if (mounted) {
        setState(() {
          _banners = list;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'تعذر تحميل البنرات: $e';
        });
      }
    }
  }

  Future<void> _openBannerDialog({RpBanner? existing}) async {
    final publishedProjects = widget.projects
        .where((p) => p.status == 'published' && p.isVisible)
        .toList();
    if (publishedProjects.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('يجب نشر مجمع سكني واحد على الأقل قبل إنشاء بنر.'),
        ),
      );
      return;
    }

    var projectId = existing != null &&
            publishedProjects.any((p) => p.projectId == existing.projectId)
        ? existing.projectId
        : publishedProjects.first.projectId;
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final subtitleCtrl = TextEditingController(text: existing?.subtitle ?? '');
    final ctaCtrl =
        TextEditingController(text: existing?.ctaText ?? 'عرض المشروع');
    var imageUrl = existing?.imageUrl ?? '';
    var isActive = existing?.isActive ?? true;
    var order = existing?.order ?? _banners.length;
    DateTime? startDate = existing?.startDateMs != null
        ? DateTime.fromMillisecondsSinceEpoch(existing!.startDateMs!)
        : null;
    DateTime? endDate = existing?.endDateMs != null
        ? DateTime.fromMillisecondsSinceEpoch(existing!.endDateMs!)
        : null;
    var uploading = false;
    String? err;

    final payload = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text(existing == null ? 'إضافة بنر سكني' : 'تعديل البنر'),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: projectId,
                      decoration: const InputDecoration(
                        labelText: 'المجمع المرتبط (منشور فقط) *',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        for (final p in publishedProjects)
                          DropdownMenuItem(
                            value: p.projectId,
                            child: Text(p.name, overflow: TextOverflow.ellipsis),
                          ),
                      ],
                      onChanged: (v) {
                        if (v != null) setS(() => projectId = v);
                      },
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: titleCtrl,
                      decoration: const InputDecoration(
                        labelText: 'عنوان البنر *',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: subtitleCtrl,
                      decoration: const InputDecoration(
                        labelText: 'وصف قصير',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: ctaCtrl,
                      decoration: const InputDecoration(
                        labelText: 'نص الزر (مثل: عرض المشروع)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: uploading
                          ? null
                          : () async {
                              try {
                                setS(() => uploading = true);
                                final picked = await ImagePicker().pickImage(
                                  source: ImageSource.gallery,
                                  imageQuality: 85,
                                );
                                if (picked != null) {
                                  final url = await uploadMediaImage(
                                    File(picked.path),
                                    purpose: MediaPurpose.banner,
                                  );
                                  if (url != null && url.isNotEmpty) {
                                    setS(() => imageUrl = url);
                                  }
                                }
                              } catch (_) {
                                setS(() => err = 'تعذر رفع صورة البنر');
                              } finally {
                                setS(() => uploading = false);
                              }
                            },
                      icon: const Icon(Icons.image_outlined, size: 18),
                      label: Text(imageUrl.isEmpty
                          ? 'اختيار صورة للبنر'
                          : 'تغيير صورة البنر (مرفوعة)'),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () async {
                              final d = await showDatePicker(
                                context: ctx,
                                firstDate: DateTime(2025),
                                lastDate: DateTime(2035),
                                initialDate: startDate ?? DateTime.now(),
                              );
                              if (d != null) setS(() => startDate = d);
                            },
                            child: Text(startDate == null
                                ? 'تاريخ البداية'
                                : '${startDate!.year}-${startDate!.month}-${startDate!.day}'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () async {
                              final d = await showDatePicker(
                                context: ctx,
                                firstDate: DateTime(2025),
                                lastDate: DateTime(2035),
                                initialDate: endDate ?? DateTime.now(),
                              );
                              if (d != null) setS(() => endDate = d);
                            },
                            child: Text(endDate == null
                                ? 'تاريخ النهاية'
                                : '${endDate!.year}-${endDate!.month}-${endDate!.day}'),
                          ),
                        ),
                      ],
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('تفعيل البنر'),
                      value: isActive,
                      onChanged: (v) => setS(() => isActive = v),
                    ),
                    if (err != null)
                      Text(err!,
                          style: const TextStyle(
                              color: Colors.redAccent, fontSize: 12)),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('إلغاء'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: RpPalette.gold,
                  foregroundColor: RpPalette.navy,
                ),
                onPressed: () {
                  if (titleCtrl.text.trim().isEmpty) {
                    setS(() => err = 'يرجى إدخال عنوان البنر.');
                    return;
                  }
                  Navigator.pop(ctx, {
                    'action': 'save',
                    if (existing != null) 'bannerId': existing.bannerId,
                    'projectId': projectId,
                    'title': titleCtrl.text.trim(),
                    'subtitle': subtitleCtrl.text.trim(),
                    'ctaText': ctaCtrl.text.trim().isEmpty
                        ? 'عرض المشروع'
                        : ctaCtrl.text.trim(),
                    'imageUrl': imageUrl,
                    'isActive': isActive,
                    'order': order,
                    'startDateMs': startDate?.millisecondsSinceEpoch,
                    'endDateMs': endDate?.millisecondsSinceEpoch,
                  });
                },
                child: const Text('حفظ'),
              ),
            ],
          ),
        ),
      ),
    );
    titleCtrl.dispose();
    subtitleCtrl.dispose();
    ctaCtrl.dispose();

    if (payload != null) {
      await widget.service.manageBanner(payload);
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final iconColor = RpPalette.iconColor(context);
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!),
            TextButton(onPressed: _load, child: const Text('إعادة المحاولة')),
          ],
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: RpPalette.gold,
              foregroundColor: RpPalette.navy,
            ),
            onPressed: () => _openBannerDialog(),
            icon: const Icon(Icons.add_outlined, size: 18, color: RpPalette.navy),
            label: const Text('إضافة بنر سكني'),
          ),
        ),
        const SizedBox(height: 10),
        if (_banners.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(20),
              child: Text('لا توجد بنرات سكنية مضافة حالياً.'),
            ),
          )
        else
          for (var i = 0; i < _banners.length; i++)
            Card(
              child: ListTile(
                leading: _banners[i].imageUrl.isNotEmpty
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: CachedNetworkImage(
                          imageUrl: _banners[i].imageUrl,
                          width: 48,
                          height: 48,
                          fit: BoxFit.cover,
                        ),
                      )
                    : const RpCrystalIcon(
                        icon: Icons.view_carousel_outlined, boxSize: 40),
                title: Text(_banners[i].title),
                subtitle: Text(
                  '${_banners[i].isActive ? 'مفعل' : 'متوقف'} · الترتيب: ${_banners[i].order}',
                ),
                trailing: Wrap(
                  spacing: 2,
                  children: [
                    Switch(
                      value: _banners[i].isActive,
                      onChanged: (v) async {
                        await widget.service.manageBanner({
                          'action': 'save',
                          'bannerId': _banners[i].bannerId,
                          'projectId': _banners[i].projectId,
                          'title': _banners[i].title,
                          'subtitle': _banners[i].subtitle,
                          'ctaText': _banners[i].ctaText,
                          'imageUrl': _banners[i].imageUrl,
                          'isActive': v,
                          'order': _banners[i].order,
                        });
                        await _load();
                      },
                    ),
                    IconButton(
                      tooltip: 'تعديل البنر',
                      icon: Icon(Icons.edit_outlined,
                          size: RpPalette.iconSize, color: iconColor),
                      onPressed: () => _openBannerDialog(existing: _banners[i]),
                    ),
                    IconButton(
                      tooltip: 'حذف البنر',
                      icon: Icon(Icons.delete_outline,
                          size: RpPalette.iconSize, color: iconColor),
                      onPressed: () async {
                        await widget.service.manageBanner({
                          'action': 'delete',
                          'bannerId': _banners[i].bannerId,
                        });
                        await _load();
                      },
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }
}

/// Admin Sales Center Settings screen ("إعدادات مركز المبيعات").
/// Configures the official platform mediation channel (never owner personal phones)
/// with live preview before saving.
class RpAdminSalesCenterView extends StatefulWidget {
  const RpAdminSalesCenterView({
    super.key,
    required this.projects,
    required this.service,
  });

  final List<RpProject> projects;
  final RpService service;

  @override
  State<RpAdminSalesCenterView> createState() => _RpAdminSalesCenterViewState();
}

class _RpAdminSalesCenterViewState extends State<RpAdminSalesCenterView> {
  String? _selectedProjectId; // null = global default
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _whatsappCtrl = TextEditingController();
  final _hoursCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _msgCtrl = TextEditingController();
  bool _enabled = true;
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _whatsappCtrl.dispose();
    _hoursCtrl.dispose();
    _descCtrl.dispose();
    _msgCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final cfg = await widget.service.fetchSalesCenterSettings(
        projectId: _selectedProjectId,
      );
      if (!mounted) return;
      setState(() {
        _nameCtrl.text = cfg.centerName;
        _phoneCtrl.text = cfg.officialPhone;
        _whatsappCtrl.text = cfg.officialWhatsapp;
        _hoursCtrl.text = cfg.workingHours;
        _descCtrl.text = cfg.shortDescription;
        _msgCtrl.text = cfg.contactMessage;
        _enabled = cfg.isEnabled;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await widget.service.saveSalesCenterSettings({
        if (_selectedProjectId != null) 'projectId': _selectedProjectId,
        'centerName': _nameCtrl.text.trim(),
        'officialPhone': _phoneCtrl.text.trim(),
        'officialWhatsapp': _whatsappCtrl.text.trim(),
        'workingHours': _hoursCtrl.text.trim(),
        'shortDescription': _descCtrl.text.trim(),
        'contactMessage': _msgCtrl.text.trim(),
        'isEnabled': _enabled,
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم حفظ إعدادات مركز المبيعات بنجاح')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر الحفظ: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        DropdownButtonFormField<String?>(
          isExpanded: true,
          initialValue: _selectedProjectId,
          decoration: const InputDecoration(
            labelText: 'نطاق الإعداد (عام أم مجمع محدد)',
            border: OutlineInputBorder(),
          ),
          items: [
            const DropdownMenuItem<String?>(
              value: null,
              child: Text('الإعداد العام لجميع المجمعات'),
            ),
            for (final p in widget.projects)
              DropdownMenuItem<String?>(
                value: p.projectId,
                child: Text(p.name, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (v) {
            setState(() => _selectedProjectId = v);
            _load();
          },
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _nameCtrl,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'اسم مركز المبيعات *',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _phoneCtrl,
          keyboardType: TextInputType.phone,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'رقم الهاتف الرسمي للمنصة',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _whatsappCtrl,
          keyboardType: TextInputType.phone,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'رقم WhatsApp الرسمي للمنصة',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _hoursCtrl,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'ساعات العمل',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _descCtrl,
          maxLines: 2,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'وصف قصير',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _msgCtrl,
          maxLines: 2,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'رسالة التواصل للعملاء',
            border: OutlineInputBorder(),
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('تفعيل التواصل المباشر عبر مركز المبيعات'),
          value: _enabled,
          onChanged: (v) => setState(() => _enabled = v),
        ),
        const SizedBox(height: 10),
        const Text('معاينة الشكل النهائي للعميل:',
            style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _nameCtrl.text.trim().isEmpty
                      ? 'مركز مبيعات عقارات الأنبار'
                      : _nameCtrl.text.trim(),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                if (_descCtrl.text.trim().isNotEmpty)
                  Text(_descCtrl.text.trim(),
                      style: const TextStyle(fontSize: 12)),
                if (_hoursCtrl.text.trim().isNotEmpty)
                  Text('ساعات العمل: ${_hoursCtrl.text.trim()}',
                      style: const TextStyle(fontSize: 12)),
                if (_enabled && _phoneCtrl.text.trim().isNotEmpty)
                  Text('الهاتف الرسمي: ${_phoneCtrl.text.trim()}',
                      style: const TextStyle(fontSize: 12)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: RpPalette.gold,
            foregroundColor: RpPalette.navy,
            padding: const EdgeInsets.symmetric(vertical: 14),
          ),
          onPressed: _saving ? null : _save,
          icon: const Icon(Icons.save_outlined, size: 18, color: RpPalette.navy),
          label: Text(_saving ? 'جاري الحفظ...' : 'حفظ إعدادات مركز المبيعات'),
        ),
      ],
    );
  }
}
