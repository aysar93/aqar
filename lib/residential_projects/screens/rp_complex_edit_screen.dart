import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../../features/property_map/models/property_location.dart';
import '../../../features/property_map/screens/location_picker_screen.dart';
import '../../../services/media_store.dart';
import '../models/rp_models.dart';
import '../services/rp_service.dart';
import '../widgets/rp_crystal_theme.dart';
import '../widgets/rp_design_system.dart';
import '../widgets/rp_map_masterplan_view.dart';
import '../widgets/rp_unified_media_manager.dart';
import 'rp_project_details_screen.dart';

/// Office-style Residential Complex creation & editing form.
/// Mirrors `EditOfficeScreen` UX: single scrollable Form, auto-populated fields,
/// unsaved-changes guard, MediaStore image uploads, LocationPickerScreen,
/// and amenities/videos/master-plan management.
class RpComplexEditScreen extends StatefulWidget {
  const RpComplexEditScreen({
    super.key,
    required this.service,
    this.project,
    this.metrics,
  });

  final RpService service;
  final RpProject? project;
  final RpDashboardMetrics? metrics;

  @override
  State<RpComplexEditScreen> createState() => _RpComplexEditScreenState();
}

enum _ComplexExitChoice { cancel, discard, save }

class _RpComplexEditScreenState extends State<RpComplexEditScreen> {
  final _formKey = GlobalKey<FormState>();
  final _imagePicker = ImagePicker();

  // 1. Basic Info
  late final _nameCtrl = TextEditingController(text: widget.project?.name ?? '');
  late final _nameEnCtrl =
      TextEditingController(text: widget.project?.nameEn ?? '');
  late final _commercialCtrl =
      TextEditingController(text: widget.project?.commercialName ?? '');
  late final _shortDescCtrl =
      TextEditingController(text: widget.project?.shortDescription ?? '');
  late final _descCtrl =
      TextEditingController(text: widget.project?.description ?? '');
  late final _devNameCtrl =
      TextEditingController(text: widget.project?.developerName ?? '');
  late final _devDescCtrl =
      TextEditingController(text: widget.project?.developerDescription ?? '');
  late final _contractorCtrl =
      TextEditingController(text: widget.project?.contractorName ?? '');
  late final _startYearCtrl =
      TextEditingController(text: widget.project?.constructionStartYear ?? '');
  late final _deliveryCtrl =
      TextEditingController(text: widget.project?.deliveryDate ?? '');
  late final _completionPctCtrl = TextEditingController(
    text: (widget.project?.completionPercentage ?? 0) > 0
        ? '${widget.project!.completionPercentage}'
        : '',
  );
  late final _licenseCtrl =
      TextEditingController(text: widget.project?.licenseNumber ?? '');
  late final _additionalCtrl =
      TextEditingController(text: widget.project?.additionalInfo ?? '');

  // 2. Location
  late String _city = (widget.project?.city.isNotEmpty == true &&
          _cities.contains(widget.project!.city))
      ? widget.project!.city
      : 'الرمادي';
  late final _districtCtrl =
      TextEditingController(text: widget.project?.district ?? '');
  late final _areaCtrl =
      TextEditingController(text: widget.project?.area ?? '');
  late final _neighborhoodCtrl =
      TextEditingController(text: widget.project?.neighborhood ?? '');
  late final _addressCtrl =
      TextEditingController(text: widget.project?.detailedAddress ?? '');
  late final _landmarkCtrl =
      TextEditingController(text: widget.project?.nearestLandmark ?? '');
  late final _mapUrlCtrl =
      TextEditingController(text: widget.project?.mapUrl ?? '');
  late double? _lat = widget.project?.latitude;
  late double? _lng = widget.project?.longitude;

  // 3. Stats & Pricing
  late final _landAreaCtrl = TextEditingController(
    text: (widget.project?.totalLandArea ?? 0) > 0
        ? '${widget.project!.totalLandArea}'
        : '',
  );
  late final _towersCtrl = TextEditingController(
    text: (widget.project?.towersCount ?? 0) > 0
        ? '${widget.project!.towersCount}'
        : '',
  );
  late final _startingPriceCtrl = TextEditingController(
    text: (widget.project?.startingPrice ?? 0) > 0
        ? widget.project!.startingPrice.toStringAsFixed(0)
        : '',
  );

  // 4. Extra Complex Specs
  late final _elevatorsCtrl =
      TextEditingController(text: widget.project?.elevatorsInfo ?? '');
  late final _parkingCtrl =
      TextEditingController(text: widget.project?.parkingInfo ?? '');
  late final _generatorsCtrl =
      TextEditingController(text: widget.project?.generatorsInfo ?? '');
  late final _energyCtrl =
      TextEditingController(text: widget.project?.energySystem ?? '');
  late final _waterCtrl =
      TextEditingController(text: widget.project?.waterSystem ?? '');
  late final _securityCtrl =
      TextEditingController(text: widget.project?.securitySystems ?? '');
  late final _sharedServicesCtrl =
      TextEditingController(text: widget.project?.sharedServices ?? '');
  late final _ownershipTermsCtrl =
      TextEditingController(text: widget.project?.ownershipTerms ?? '');
  late final _maintenanceCtrl =
      TextEditingController(text: widget.project?.maintenanceDetails ?? '');

  // Status & Type
  static const _allowedProjectTypes = {
    'residential_complex',
    'towers',
    'villas',
    'mixed_use',
  };
  static const _allowedConstructionStatuses = {
    'planning',
    'under_construction',
    'available',
    'completed',
    'paused',
    'hidden',
  };
  static const _allowedPublishStatuses = {
    'draft',
    'pending_review',
    'published',
    'paused',
    'hidden',
  };
  late String _projectType =
      _allowedProjectTypes.contains(widget.project?.projectType)
          ? widget.project!.projectType
          : 'residential_complex';
  late String _constructionStatus =
      _allowedConstructionStatuses.contains(widget.project?.constructionStatus)
          ? widget.project!.constructionStatus
          : 'under_construction';
  late String _publishStatus =
      _allowedPublishStatuses.contains(widget.project?.status)
          ? widget.project!.status
          : 'draft';
  late bool _priceApproved = widget.project?.priceApproved ?? false;
  late bool _legalDocsVerified = widget.project?.legalDocsVerified ?? false;

  // Media, Identity, Masterplan & Amenities
  late String _logoUrl = widget.project?.logoUrl ?? '';
  late String _homeImageUrl = widget.project?.homeImageUrl ?? '';
  late String _coverImageUrl = widget.project?.coverImageUrl ?? '';
  late final List<String> _galleryImages =
      List<String>.from(widget.project?.mediaUrls ?? const []);
  late List<Map<String, dynamic>> _videos = List<Map<String, dynamic>>.from(
    (widget.project?.videos ?? const []).map((e) => Map<String, dynamic>.from(e)),
  );
  late final List<String> _masterPlanUrls =
      List<String>.from(widget.project?.masterPlanUrls ?? const []);
  late final List<String> _selectedAmenities =
      List<String>.from(widget.project?.existingAmenities ?? const []);

  final _customAmenityCtrl = TextEditingController();
  bool _isSaving = false;
  bool _isUploadingMedia = false;

  final _secBasicKey = GlobalKey();
  final _secLocationKey = GlobalKey();
  final _secStatsKey = GlobalKey();
  final _secMediaKey = GlobalKey();
  final _secAmenitiesKey = GlobalKey();
  final _secPublishKey = GlobalKey();

  static const _cities = [
    'الأنبار',
    'الرمادي',
    'الفلوجة',
    'هيت',
    'حديثة',
    'عانة',
    'راوة',
    'القائم',
    'الرطبة',
    'الحبانية',
    'الصقلاوية',
    'أخرى',
  ];

  @override
  void dispose() {
    for (final c in [
      _nameCtrl,
      _nameEnCtrl,
      _commercialCtrl,
      _shortDescCtrl,
      _descCtrl,
      _devNameCtrl,
      _devDescCtrl,
      _contractorCtrl,
      _startYearCtrl,
      _deliveryCtrl,
      _completionPctCtrl,
      _licenseCtrl,
      _additionalCtrl,
      _districtCtrl,
      _areaCtrl,
      _neighborhoodCtrl,
      _addressCtrl,
      _landmarkCtrl,
      _mapUrlCtrl,
      _landAreaCtrl,
      _towersCtrl,
      _startingPriceCtrl,
      _elevatorsCtrl,
      _parkingCtrl,
      _generatorsCtrl,
      _energyCtrl,
      _waterCtrl,
      _securityCtrl,
      _sharedServicesCtrl,
      _ownershipTermsCtrl,
      _maintenanceCtrl,
      _customAmenityCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _hasUnsavedChanges {
    final p = widget.project;
    if (p == null) {
      return _nameCtrl.text.trim().isNotEmpty ||
          _descCtrl.text.trim().isNotEmpty ||
          _galleryImages.isNotEmpty ||
          _selectedAmenities.isNotEmpty;
    }
    return _nameCtrl.text.trim() != p.name ||
        _nameEnCtrl.text.trim() != p.nameEn ||
        _descCtrl.text.trim() != p.description ||
        _areaCtrl.text.trim() != p.area ||
        _city != p.city ||
        _coverImageUrl != p.coverImageUrl ||
        _galleryImages.length != p.mediaUrls.length ||
        _selectedAmenities.length != p.existingAmenities.length ||
        _publishStatus != p.status ||
        _constructionStatus != p.constructionStatus;
  }

  Future<bool> _handleBackNavigation() async {
    if (_isSaving || !_hasUnsavedChanges) return !_isSaving;
    final choice = await showDialog<_ComplexExitChoice>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تغييرات غير محفوظة'),
          content: const Text('هل تريد حفظ التعديلات قبل المغادرة؟'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, _ComplexExitChoice.cancel),
              child: const Text('إلغاء'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, _ComplexExitChoice.discard),
              child: const Text('تجاهل التعديل'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: RpPalette.gold,
                foregroundColor: RpPalette.navy,
                minimumSize: const Size(0, 42),
              ),
              onPressed: () => Navigator.pop(ctx, _ComplexExitChoice.save),
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
    if (choice == _ComplexExitChoice.discard) return true;
    if (choice == _ComplexExitChoice.save) {
      return _saveComplex();
    }
    return false;
  }

  Future<String?> _pickAndUploadImage() async {
    try {
      setState(() => _isUploadingMedia = true);
      final selected = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
      );
      if (selected == null) return null;
      final url = await uploadMediaImage(
        File(selected.path),
        purpose: MediaPurpose.property,
      );
      if (url == null || url.trim().isEmpty) {
        throw StateError('تعذر رفع الصورة');
      }
      return url;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر اختيار أو رفع الصورة.')),
        );
      }
      return null;
    } finally {
      if (mounted) {
        setState(() {
          _isUploadingMedia = false;
        });
      }
    }
  }

  void _openPreview() {
    final previewProject = RpProject(
      projectId: widget.project?.projectId ?? 'preview',
      name: _nameCtrl.text.trim().isEmpty ? 'معاينة المجمع' : _nameCtrl.text.trim(),
      nameEn: _nameEnCtrl.text.trim(),
      commercialName: _commercialCtrl.text.trim(),
      shortDescription: _shortDescCtrl.text.trim(),
      description: _descCtrl.text.trim(),
      city: _city,
      district: _districtCtrl.text.trim(),
      area: _areaCtrl.text.trim(),
      nearestLandmark: _landmarkCtrl.text.trim(),
      constructionStatus: _constructionStatus,
      existingAmenities: _selectedAmenities,
      logoUrl: _logoUrl,
      homeImageUrl: _homeImageUrl,
      coverImageUrl: _coverImageUrl,
      mediaUrls: _galleryImages,
      videos: _videos,
      masterPlanUrls: _masterPlanUrls,
      latitude: _lat,
      longitude: _lng,
      startingPrice: double.tryParse(_startingPriceCtrl.text.trim()) ?? 0,
      status: _publishStatus,
      isVisible: true,
    );
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RpProjectDetailsScreen(
          project: previewProject,
          service: widget.service,
          initialUnits: const [],
        ),
      ),
    );
  }

  Future<void> _jumpTo(GlobalKey key) async {
    final ctx = key.currentContext;
    if (ctx != null) {
      await Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOut,
      );
    }
  }

  Future<void> _pickLocation() async {
    final initial = (_lat != null && _lng != null)
        ? PropertyLocation(
            city: _city,
            district: _areaCtrl.text.trim(),
            latitude: _lat!,
            longitude: _lng!,
          )
        : null;
    final picked = await Navigator.push<PropertyLocation>(
      context,
      MaterialPageRoute(
        builder: (_) => LocationPickerScreen(initialLocation: initial),
      ),
    );
    if (picked != null && mounted) {
      setState(() {
        _lat = picked.latitude;
        _lng = picked.longitude;
        if (picked.city.isNotEmpty && _cities.contains(picked.city)) {
          _city = picked.city;
        }
        if (picked.district.isNotEmpty && _areaCtrl.text.trim().isEmpty) {
          _areaCtrl.text = picked.district;
        }
      });
    }
  }

  Future<void> _addVideoDialog() async {
    final titleCtrl = TextEditingController();
    final urlCtrl = TextEditingController();
    String category = 'فيديو المشروع';
    final res = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('إضافة فيديو للمجمع'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: titleCtrl,
                    decoration:
                        const InputDecoration(labelText: 'عنوان الفيديو *'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: urlCtrl,
                    decoration:
                        const InputDecoration(labelText: 'رابط الفيديو (HTTPS) *'),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: category,
                    decoration: const InputDecoration(labelText: 'التصنيف'),
                    items: const [
                      DropdownMenuItem(
                          value: 'فيديو المشروع', child: Text('فيديو المشروع')),
                      DropdownMenuItem(
                          value: 'مراحل الإنشاء', child: Text('مراحل الإنشاء')),
                      DropdownMenuItem(
                          value: 'جولة داخلية', child: Text('جولة داخلية')),
                      DropdownMenuItem(
                          value: 'جولة خارجية', child: Text('جولة خارجية')),
                    ],
                    onChanged: (v) {
                      if (v != null) setS(() => category = v);
                    },
                  ),
                ],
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
                  minimumSize: const Size(0, 42),
                ),
                onPressed: () {
                  final u = urlCtrl.text.trim();
                  if (titleCtrl.text.trim().isEmpty ||
                      !u.startsWith('https://')) {
                    return;
                  }
                  Navigator.pop(ctx, {
                    'title': titleCtrl.text.trim(),
                    'url': u,
                    'category': category,
                  });
                },
                child: const Text('إضافة'),
              ),
            ],
          ),
        ),
      ),
    );
    Future<void>.delayed(const Duration(milliseconds: 300), () {
      titleCtrl.dispose();
      urlCtrl.dispose();
    });
    if (res != null && mounted) {
      setState(() => _videos.add(res));
    }
  }

  Future<bool> _confirmDelete(String itemLabel) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تأكيد الحذف'),
          content: Text('هل تريد حذف $itemLabel من معرض المجمع؟'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(0, 42),
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('تأكيد الحذف'),
            ),
          ],
        ),
      ),
    );
    return ok == true;
  }

  Future<bool> _saveComplex({String? overrideStatus}) async {
    if (_isSaving) return false;
    if (!(_formKey.currentState?.validate() ?? false)) return false;

    final descCombined = '${_shortDescCtrl.text} ${_descCtrl.text}';
    if (RpContactGuard.containsContactLeakage(descCombined)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('يُمنع تضمين أرقام تواصل أو روابط خارجية في وصف المجمع.'),
        ),
      );
      return false;
    }

    setState(() => _isSaving = true);
    final statusToSave = overrideStatus ?? _publishStatus;
    try {
      final payload = <String, dynamic>{
        if (widget.project != null) 'projectId': widget.project!.projectId,
        'name': _nameCtrl.text.trim(),
        'nameEn': _nameEnCtrl.text.trim(),
        'commercialName': _commercialCtrl.text.trim(),
        'shortDescription': _shortDescCtrl.text.trim(),
        'description': _descCtrl.text.trim(),
        'projectType': _projectType,
        'constructionStatus': _constructionStatus,
        'constructionStartYear': _startYearCtrl.text.trim(),
        'deliveryDate': _deliveryCtrl.text.trim(),
        'completionPercentage':
            int.tryParse(_completionPctCtrl.text.trim()) ?? 0,
        'licenseNumber': _licenseCtrl.text.trim(),
        'developerName': _devNameCtrl.text.trim(),
        'developerDescription': _devDescCtrl.text.trim(),
        'contractorName': _contractorCtrl.text.trim(),
        'additionalInfo': _additionalCtrl.text.trim(),
        'city': _city,
        'district': _districtCtrl.text.trim(),
        'area': _areaCtrl.text.trim(),
        'neighborhood': _neighborhoodCtrl.text.trim(),
        'detailedAddress': _addressCtrl.text.trim(),
        'nearestLandmark': _landmarkCtrl.text.trim(),
        'mapUrl': _mapUrlCtrl.text.trim(),
        if (_lat != null) 'latitude': _lat,
        if (_lng != null) 'longitude': _lng,
        'totalLandArea': double.tryParse(_landAreaCtrl.text.trim()) ?? 0,
        'towersCount': int.tryParse(_towersCtrl.text.trim()) ?? 0,
        'startingPrice': double.tryParse(_startingPriceCtrl.text.trim()) ?? 0,
        'elevatorsInfo': _elevatorsCtrl.text.trim(),
        'parkingInfo': _parkingCtrl.text.trim(),
        'generatorsInfo': _generatorsCtrl.text.trim(),
        'energySystem': _energyCtrl.text.trim(),
        'waterSystem': _waterCtrl.text.trim(),
        'securitySystems': _securityCtrl.text.trim(),
        'sharedServices': _sharedServicesCtrl.text.trim(),
        'ownershipTerms': _ownershipTermsCtrl.text.trim(),
        'maintenanceDetails': _maintenanceCtrl.text.trim(),
        'existingAmenities': _selectedAmenities,
        'plannedAmenities': widget.project?.plannedAmenities ?? const <String>[],
        'logoUrl': _logoUrl,
        'homeImageUrl': _homeImageUrl,
        'coverImageUrl': _coverImageUrl,
        'mediaUrls': _galleryImages,
        'videos': _videos,
        'masterPlanUrls': _masterPlanUrls,
        'priceApproved': _priceApproved,
        'legalDocsVerified': _legalDocsVerified,
        'status': statusToSave,
        'isVisible': statusToSave == 'published',
      };
      await widget.service.saveProject(payload);
      if (!mounted) return true;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم حفظ بيانات المجمع بنجاح')),
      );
      Navigator.pop(context, true);
      return true;
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر حفظ بيانات المجمع: $e')),
        );
      }
      return false;
    }
  }

  Widget _sectionHeader(String title, IconData icon) {
    return Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 10),
      child: Row(
        children: [
          RpCrystalIcon(icon: icon, boxSize: 36, borderRadius: 10),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.project != null;
    final iconColor = RpPalette.iconColor(context);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final navigator = Navigator.of(context);
        final ok = await _handleBackNavigation();
        if (ok && mounted) navigator.pop();
      },
      child: Theme(
        data: RpDesignSystem.theme(context),
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            appBar: AppBar(
              backgroundColor: RpPalette.navy,
              foregroundColor: Colors.white,
              leading: IconButton(
                tooltip: 'رجوع',
                icon: const Icon(Icons.arrow_back_rounded,
                    size: 22, color: RpPalette.iconOnDark),
                onPressed: () async {
                  final navigator = Navigator.of(context);
                  final ok = await _handleBackNavigation();
                  if (ok && mounted) navigator.pop();
                },
              ),
              title: Text(isEdit ? 'تعديل بيانات المجمع' : 'إضافة مجمع سكني'),
            actions: [
              IconButton(
                tooltip: 'معاينة المجمع',
                onPressed: _openPreview,
                icon: const Icon(Icons.visibility_outlined),
              ),
              IconButton(
                tooltip: 'حفظ التعديلات',
                onPressed: _isSaving ? null : () => _saveComplex(),
                icon: const Icon(Icons.save_outlined),
              ),
            ],
          ),
          body: Form(
            key: _formKey,
            child: SingleChildScrollView(
              key: const ValueKey('rp_edit_list'),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final sec in [
                        MapEntry('البيانات الأساسية', _secBasicKey),
                        MapEntry('الموقع', _secLocationKey),
                        MapEntry('الإحصائيات', _secStatsKey),
                        MapEntry('الصور والفيديوهات', _secMediaKey),
                        MapEntry('الخدمات', _secAmenitiesKey),
                        MapEntry('المراجعة والحفظ', _secPublishKey),
                      ])
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 6),
                          child: ActionChip(
                            label: Text(sec.key, style: const TextStyle(fontSize: 12)),
                            onPressed: () => _jumpTo(sec.value),
                          ),
                        ),
                    ],
                  ),
                ),
                // 1. Basic Info
                Container(
                  key: _secBasicKey,
                  child: _sectionHeader(
                      'أولاً: المعلومات الأساسية', Icons.apartment_outlined),
                ),
                TextFormField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'اسم المجمع بالعربية *',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? 'اسم المجمع مطلوب' : null,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _nameEnCtrl,
                  decoration: const InputDecoration(
                    labelText: 'اسم المجمع بالإنجليزية',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _commercialCtrl,
                  decoration: const InputDecoration(
                    labelText: 'الاسم التجاري',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _shortDescCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'وصف مختصر',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _descCtrl,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: 'وصف تفصيلي للمجمع',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _constructionStatus,
                  decoration: const InputDecoration(
                    labelText: 'حالة الإنشاء والمشروع',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'planning', child: Text('قيد التخطيط')),
                    DropdownMenuItem(
                        value: 'under_construction', child: Text('تحت الإنشاء')),
                    DropdownMenuItem(
                        value: 'available', child: Text('متاح للحجز أو الشراء')),
                    DropdownMenuItem(value: 'completed', child: Text('مكتمل')),
                    DropdownMenuItem(value: 'paused', child: Text('متوقف مؤقتاً')),
                    DropdownMenuItem(value: 'hidden', child: Text('غير معروض')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _constructionStatus = v);
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _projectType,
                  decoration: const InputDecoration(
                    labelText: 'نوع المشروع',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(
                        value: 'residential_complex', child: Text('مجمع سكني')),
                    DropdownMenuItem(value: 'towers', child: Text('أبراج سكنية')),
                    DropdownMenuItem(value: 'villas', child: Text('مجمع فلل')),
                    DropdownMenuItem(
                        value: 'mixed_use', child: Text('متعدد الاستخدام')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _projectType = v);
                  },
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _devNameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'الجهة المطورة',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _contractorCtrl,
                  decoration: const InputDecoration(
                    labelText: 'الجهة المنفذة (اختياري)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _startYearCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'سنة بدء الإنشاء',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextFormField(
                        controller: _deliveryCtrl,
                        decoration: const InputDecoration(
                          labelText: 'موعد الإنجاز المتوقع',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _completionPctCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'نسبة الإنجاز %',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextFormField(
                        controller: _licenseCtrl,
                        decoration: const InputDecoration(
                          labelText: 'رقم الترخيص',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _additionalCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'معلومات إضافية',
                    border: OutlineInputBorder(),
                  ),
                ),

                // 2. Location
                Container(
                  key: _secLocationKey,
                  child: _sectionHeader(
                      'ثانياً: الموقع والخريطة', Icons.location_on_outlined),
                ),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _cities.contains(_city) ? _city : 'أخرى',
                  decoration: const InputDecoration(
                    labelText: 'المدينة / المحافظة',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final c in _cities)
                      DropdownMenuItem(value: c, child: Text(c)),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _city = v);
                  },
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _districtCtrl,
                        decoration: const InputDecoration(
                          labelText: 'القضاء',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextFormField(
                        controller: _areaCtrl,
                        decoration: const InputDecoration(
                          labelText: 'المنطقة',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _neighborhoodCtrl,
                        decoration: const InputDecoration(
                          labelText: 'الحي',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextFormField(
                        controller: _landmarkCtrl,
                        decoration: const InputDecoration(
                          labelText: 'أقرب معلم',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _addressCtrl,
                  decoration: const InputDecoration(
                    labelText: 'العنوان التفصيلي',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                Card(
                  child: ListTile(
                    leading: const RpCrystalIcon(icon: Icons.map_outlined),
                    title: Text(_lat != null && _lng != null
                        ? 'الإحداثيات: ${_lat!.toStringAsFixed(5)}, ${_lng!.toStringAsFixed(5)}'
                        : 'لم يتم تحديد إحداثيات الخريطة'),
                    subtitle: const Text('تحديد الموقع الفعلي على خريطة الأنبار'),
                    trailing: Wrap(
                      spacing: 4,
                      children: [
                        TextButton(
                          onPressed: _pickLocation,
                          child: const Text('تحديد الموقع'),
                        ),
                        if (_lat != null && widget.project != null)
                          IconButton(
                            tooltip: 'معاينة الخريطة',
                            icon: Icon(Icons.visibility_outlined,
                                size: RpPalette.iconSize, color: iconColor),
                            onPressed: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => RpComplexMapScreen(
                                    project: RpProject(
                                      projectId: widget.project!.projectId,
                                      name: _nameCtrl.text.trim(),
                                      city: _city,
                                      area: _areaCtrl.text.trim(),
                                      latitude: _lat,
                                      longitude: _lng,
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                      ],
                    ),
                  ),
                ),

                // 3. Stats
                Container(
                  key: _secStatsKey,
                  child: _sectionHeader(
                      'ثالثاً: الإحصائيات والسعر', Icons.analytics_outlined),
                ),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _landAreaCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'مساحة الأرض الإجمالية (م²)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextFormField(
                        controller: _towersCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'عدد الأبراج',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _startingPriceCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'السعر الابتدائي المرجعي (د.ع)',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (widget.metrics != null) ...[
                  const SizedBox(height: 8),
                  Card(
                    child: ListTile(
                      leading: const RpCrystalIcon(icon: Icons.calculate_outlined),
                      title: const Text('إحصائيات قاعدة البيانات الحية'),
                      subtitle: Text(
                        'المباني: ${widget.metrics!.buildings} · الطوابق: ${widget.metrics!.floors} · الوحدات: ${widget.metrics!.units} · المتاحة: ${widget.metrics!.availableUnits}',
                      ),
                    ),
                  ),
                ],

                // 4. Complex Identity & Unified Media Manager
                Container(
                  key: _secMediaKey,
                  child: _sectionHeader(
                      'رابعاً: هوية وصور المجمع والمعرض', Icons.perm_media_outlined),
                ),
                RpComplexIdentitySection(
                  logoUrl: _logoUrl,
                  homeImageUrl: _homeImageUrl,
                  coverImageUrl: _coverImageUrl,
                  isUploading: _isUploadingMedia,
                  onPickLogo: () async {
                    final u = await _pickAndUploadImage();
                    if (u != null && mounted) {
                      setState(() => _logoUrl = u);
                    }
                  },
                  onRemoveLogo: () => setState(() => _logoUrl = ''),
                  onPickHomeImage: () async {
                    final u = await _pickAndUploadImage();
                    if (u != null && mounted) {
                      setState(() => _homeImageUrl = u);
                    }
                  },
                  onRemoveHomeImage: () => setState(() => _homeImageUrl = ''),
                  onPickCoverImage: () async {
                    final u = await _pickAndUploadImage();
                    if (u != null && mounted) {
                      setState(() => _coverImageUrl = u);
                    }
                  },
                  onRemoveCoverImage: () => setState(() => _coverImageUrl = ''),
                ),
                RpUnifiedMediaManager(
                  projectId: widget.project?.projectId ?? '',
                  images: _galleryImages,
                  videos: _videos,
                  coverImageUrl: _coverImageUrl,
                  onImagesChanged: (next) => setState(() {
                    _galleryImages
                      ..clear()
                      ..addAll(next);
                  }),
                  onVideosChanged: (next) => setState(() {
                    _videos = next;
                  }),
                  onSetCoverImage: (url) => setState(() => _coverImageUrl = url),
                  onConfirmDelete: _confirmDelete,
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _isUploadingMedia
                          ? null
                          : () async {
                              final u = await _pickAndUploadImage();
                              if (u != null && mounted) {
                                setState(() {
                                  _masterPlanUrls
                                    ..clear()
                                    ..add(u);
                                });
                              }
                            },
                      icon: Icon(Icons.map_outlined, size: 18, color: iconColor),
                      label: Text(_masterPlanUrls.isEmpty
                          ? 'رفع مخطط الأرض'
                          : 'استبدال مخطط الأرض'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _isUploadingMedia ? null : _addVideoDialog,
                      icon: Icon(Icons.link_outlined, size: 18, color: iconColor),
                      label: const Text('إضافة رابط فيديو خارجي'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'الشعار: ${_logoUrl.isNotEmpty ? 'مرفوع' : 'غير مرفوع'} · الرئيسية: ${_homeImageUrl.isNotEmpty ? 'مرفوعة' : 'غير مرفوعة'} · الغلاف: ${_coverImageUrl.isNotEmpty ? 'مرفوع' : 'غير مرفوع'} · المخطط: ${_masterPlanUrls.isNotEmpty ? 'مرفوع' : 'غير مرفوع'}',
                  style: TextStyle(fontSize: 12, color: iconColor),
                ),

                // 5. Amenities
                Container(
                  key: _secAmenitiesKey,
                  child: _sectionHeader(
                      'خامساً: وسائل الراحة والخدمات', Icons.grid_view_outlined),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final a in RpAmenityCatalog.presets)
                      FilterChip(
                        avatar: Icon(a.icon, size: 16, color: iconColor),
                        label: Text(a.name),
                        selected: _selectedAmenities.contains(a.name),
                        onSelected: (sel) {
                          setState(() {
                            if (sel) {
                              if (!_selectedAmenities.contains(a.name)) {
                                _selectedAmenities.add(a.name);
                              }
                            } else {
                              _selectedAmenities.remove(a.name);
                            }
                          });
                        },
                      ),
                    for (final custom in _selectedAmenities.where(
                      (s) => !RpAmenityCatalog.presets.any((p) => p.name == s),
                    ))
                      FilterChip(
                        avatar: Icon(
                          RpAmenityCatalog.iconFor(custom),
                          size: 16,
                          color: iconColor,
                        ),
                        label: Text(custom),
                        selected: true,
                        onSelected: (sel) {
                          if (!sel) {
                            setState(() => _selectedAmenities.remove(custom));
                          }
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _customAmenityCtrl,
                        decoration: const InputDecoration(
                          labelText: 'إضافة خدمة مخصصة',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size(0, 44),
                      ),
                      onPressed: () {
                        final txt = _customAmenityCtrl.text.trim();
                        if (txt.isEmpty) return;
                        if (!_selectedAmenities.contains(txt)) {
                          setState(() => _selectedAmenities.add(txt));
                        }
                        _customAmenityCtrl.clear();
                      },
                      child: const Text('إضافة'),
                    ),
                  ],
                ),

                // 6. Extra Specs & Publishing
                Container(
                  key: _secPublishKey,
                  child: _sectionHeader(
                      'سادساً: الخدمات الإضافية والنشر', Icons.settings_outlined),
                ),
                TextFormField(
                  controller: _elevatorsCtrl,
                  decoration: const InputDecoration(
                    labelText: 'المصاعد',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _parkingCtrl,
                  decoration: const InputDecoration(
                    labelText: 'مواقف السيارات',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _generatorsCtrl,
                  decoration: const InputDecoration(
                    labelText: 'المولدات ومنظومة الطاقة',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _securityCtrl,
                  decoration: const InputDecoration(
                    labelText: 'أنظمة الحماية والصيانة',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _ownershipTermsCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'شروط الشراء أو التملك',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _publishStatus,
                  decoration: const InputDecoration(
                    labelText: 'حالة النشر',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'draft', child: Text('مسودة')),
                    DropdownMenuItem(
                        value: 'pending_review', child: Text('قيد المراجعة')),
                    DropdownMenuItem(value: 'published', child: Text('منشور')),
                    DropdownMenuItem(value: 'paused', child: Text('متوقف مؤقتاً')),
                    DropdownMenuItem(value: 'hidden', child: Text('غير معروض')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _publishStatus = v);
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('اعتماد السعر المعلن'),
                  value: _priceApproved,
                  onChanged: (v) => setState(() => _priceApproved = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('التحقق من الوثائق القانونية'),
                  value: _legalDocsVerified,
                  onChanged: (v) => setState(() => _legalDocsVerified = v),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _isSaving
                            ? null
                            : () => _saveComplex(overrideStatus: 'draft'),
                        child: const Text('حفظ كمسودة'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: RpPalette.gold,
                          foregroundColor: RpPalette.navy,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        onPressed: _isSaving ? null : () => _saveComplex(),
                        icon: _isSaving
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.save_outlined,
                                size: 18, color: RpPalette.navy),
                        label: Text(
                          _isSaving ? 'جاري الحفظ...' : 'حفظ التعديلات',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                  ],
                ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
    );
  }
}
