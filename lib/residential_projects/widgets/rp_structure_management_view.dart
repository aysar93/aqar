import 'dart:io';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../bookings/booking_storage_resolver.dart';
import '../models/rp_models.dart';
import '../services/rp_service.dart';
import 'rp_mediation_dialogs.dart';

/// Complete Building -> Floor -> Unit management view for Residential Projects.
/// Supports listing, inspecting details, creating, editing (preserving all
/// existing fields & optimistic concurrency timestamp), and logical pause/unlist
/// without destructive deletion.
class RpStructureManagementView extends StatefulWidget {
  const RpStructureManagementView({
    super.key,
    required this.projects,
    required this.service,
    required this.initialMode, // 'buildings_floors' | 'units'
    required this.onRefreshParent,
    this.metrics,
  });

  final List<RpProject> projects;
  final RpService service;
  final String initialMode;
  final Future<void> Function() onRefreshParent;
  final RpDashboardMetrics? metrics;

  @override
  State<RpStructureManagementView> createState() =>
      _RpStructureManagementViewState();
}

class _RpStructureManagementViewState extends State<RpStructureManagementView> {
  String? _selectedProjectId;
  String? _selectedBuildingId;
  String? _selectedFloorId;

  List<RpBuilding> _buildings = [];
  List<RpFloor> _floors = [];
  List<RpUnit> _units = [];

  bool _loading = false;
  String? _error;
  String? _feedback;

  @override
  void initState() {
    super.initState();
    if (widget.projects.isNotEmpty) {
      _selectedProjectId = widget.projects.first.projectId;
      _loadProjectStructures();
    }
  }

  @override
  void didUpdateWidget(covariant RpStructureManagementView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_selectedProjectId == null && widget.projects.isNotEmpty) {
      _selectedProjectId = widget.projects.first.projectId;
      _loadProjectStructures();
    } else if (_selectedProjectId != null &&
        widget.projects.every((p) => p.projectId != _selectedProjectId)) {
      _selectedProjectId =
          widget.projects.isNotEmpty ? widget.projects.first.projectId : null;
      _selectedBuildingId = null;
      _selectedFloorId = null;
      if (_selectedProjectId != null) {
        _loadProjectStructures();
      }
    }
  }

  Future<void> _loadProjectStructures() async {
    final pid = _selectedProjectId;
    if (pid == null || pid.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final buildings = await widget.service.fetchProjectBuildings(pid);
      String? bId = _selectedBuildingId;
      if (bId == null || buildings.every((b) => b.buildingId != bId)) {
        bId = buildings.isNotEmpty ? buildings.first.buildingId : null;
      }
      final floors = bId != null
          ? await widget.service.fetchBuildingFloors(pid, bId)
          : <RpFloor>[];
      String? fId = _selectedFloorId;
      if (fId != null && floors.every((f) => f.floorId != fId)) {
        fId = null;
      }
      final units = await widget.service.fetchProjectUnitsForManagement(
        pid,
        buildingId: bId,
        floorId: fId,
      );
      if (!mounted) return;
      setState(() {
        _buildings = buildings;
        _selectedBuildingId = bId;
        _floors = floors;
        _selectedFloorId = fId;
        _units = units;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'تعذر تحميل بيانات الهيكلية: $e';
      });
    }
  }

  Future<void> _selectBuilding(String buildingId) async {
    final pid = _selectedProjectId;
    if (pid == null) return;
    setState(() {
      _selectedBuildingId = buildingId;
      _selectedFloorId = null;
      _loading = true;
      _error = null;
    });
    try {
      final floors = await widget.service.fetchBuildingFloors(pid, buildingId);
      final units = await widget.service.fetchProjectUnitsForManagement(
        pid,
        buildingId: buildingId,
      );
      if (!mounted) return;
      setState(() {
        _floors = floors;
        _units = units;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'تعذر تحميل طوابق المبنى: $e';
      });
    }
  }

  Future<void> _selectFloor(String? floorId) async {
    final pid = _selectedProjectId;
    final bid = _selectedBuildingId;
    if (pid == null) return;
    setState(() {
      _selectedFloorId = floorId;
      _loading = true;
      _error = null;
    });
    try {
      final units = await widget.service.fetchProjectUnitsForManagement(
        pid,
        buildingId: bid,
        floorId: floorId,
      );
      if (!mounted) return;
      setState(() {
        _units = units;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'تعذر تحميل الوحدات: $e';
      });
    }
  }

  Future<void> _openBuildingDialog({RpBuilding? existing}) async {
    final pid = _selectedProjectId;
    if (pid == null) return;
    final payload = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _BuildingFormDialog(projectId: pid, existing: existing),
    );
    if (payload != null) {
      await _saveStructurePayload(
        payload,
        existing == null ? 'تمت إضافة المبنى بنجاح' : 'تم تحديث المبنى بنجاح',
      );
    }
  }

  Future<void> _openFloorDialog({RpFloor? existing}) async {
    final pid = _selectedProjectId;
    final bid = existing?.buildingId ?? _selectedBuildingId;
    if (pid == null || bid == null || bid.isEmpty) return;
    final payload = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _FloorFormDialog(
        projectId: pid,
        buildingId: bid,
        existing: existing,
      ),
    );
    if (payload != null) {
      await _saveStructurePayload(
        payload,
        existing == null ? 'تمت إضافة الطابق بنجاح' : 'تم تحديث الطابق بنجاح',
      );
    }
  }

  Future<void> _openUnitDialog({RpUnit? existing}) async {
    final pid = _selectedProjectId;
    final bid = existing?.buildingId ?? _selectedBuildingId;
    final fid = existing?.floorId ??
        _selectedFloorId ??
        (_floors.isNotEmpty ? _floors.first.floorId : null);
    if (pid == null || bid == null || fid == null) return;

    final payload = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _UnitFormDialog(
        projectId: pid,
        buildingId: bid,
        floorId: fid,
        existing: existing,
      ),
    );
    if (payload != null) {
      final removedUrls = (payload.remove('_removedStorageUrls') as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const <String>[];
      await _saveStructurePayload(
        payload,
        existing == null ? 'تمت إضافة الوحدة بنجاح' : 'تم تحديث الوحدة بنجاح',
      );
      if (_error == null && removedUrls.isNotEmpty) {
        final kept = (payload['images'] as List?)
                ?.map((e) => e.toString())
                .toSet() ??
            const <String>{};
        for (final url in removedUrls) {
          if (!kept.contains(url)) {
            await _safeDeleteUnitStorageUrl(url, pid);
          }
        }
      }
    }
  }

  static Future<void> _safeDeleteUnitStorageUrl(
    String url,
    String projectId,
  ) async {
    try {
      final trimmed = url.trim();
      if (!trimmed.startsWith('https://')) return;
      final ref = BookingStorageResolver.refFor(trimmed);
      // Delete ONLY files strictly owned by this project's units namespace
      if (!ref.fullPath.startsWith('rp_media/$projectId/units/')) return;
      await ref.delete();
    } catch (_) {
      // Non-fatal: never block unit save or crash if object is already gone
    }
  }

  Future<void> _saveStructurePayload(
    Map<String, dynamic> payload,
    String successMessage,
  ) async {
    setState(() {
      _loading = true;
      _error = null;
      _feedback = null;
    });
    try {
      await widget.service.saveStructure(payload);
      if (!mounted) return;
      setState(() => _feedback = successMessage);
      await _loadProjectStructures();
      await widget.onRefreshParent();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'تعذر حفظ البيانات: $e';
      });
    }
  }

  void _showUnitDetails(RpUnit unit) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('تفاصيل الوحدة ${unit.unitNumber}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('النوع: ${RpLabels.unitType(unit.unitType)}'),
              Text('الحالة: ${RpLabels.unitStatus(unit.status)}'),
              Text('المساحة الإجمالية: ${unit.grossArea} م²'),
              Text('السعر: ${unit.price.toStringAsFixed(0)} د.ع'),
              if (unit.description.isNotEmpty) Text('الوصف: ${unit.description}'),
              Text('عدد الصور المرفقة: ${unit.images.length}'),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إغلاق'),
            ),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
              onPressed: () {
                Navigator.pop(ctx);
                showDialog<void>(
                  context: context,
                  builder: (_) => Directionality(
                    textDirection: TextDirection.rtl,
                    child: Dialog(
                      insetPadding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 20),
                      child: SizedBox(
                        width: 520,
                        height: 540,
                        child: Column(
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 10, 14, 4),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'سجل مراسلات الوحدة ${unit.unitNumber}',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 15),
                                    ),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.close),
                                    onPressed: () => Navigator.pop(context),
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              child: RpMediationLogView(
                                projects: widget.projects,
                                requests: const [],
                                service: widget.service,
                                cardBg: Theme.of(context).cardColor,
                                initialProjectId: unit.projectId,
                                initialUnitId: unit.unitId,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.forum_outlined, size: 16),
              label: const Text('سجل المراسلات'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: RpPalette.gold,
                foregroundColor: RpPalette.navy,
                minimumSize: const Size(0, 40),
              ),
              onPressed: () {
                Navigator.pop(ctx);
                _openUnitDialog(existing: unit);
              },
              child: const Text('تعديل الوحدة'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final iconColor = RpPalette.iconColor(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;

    if (widget.projects.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text(
            'أضف مشروعاً أولاً قبل إدارة المباني والطوابق والوحدات.',
            style: TextStyle(color: iconColor),
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          color: cardBg,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'التسلسل الإلزامي: المشروع ← المبنى ← الطابق ← الوحدة',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: iconColor,
                  ),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _selectedProjectId,
                  decoration: const InputDecoration(
                    labelText: 'المشروع المحدد',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    for (final p in widget.projects)
                      DropdownMenuItem(
                        value: p.projectId,
                        child: Text(p.name, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null && v != _selectedProjectId) {
                      setState(() {
                        _selectedProjectId = v;
                        _selectedBuildingId = null;
                        _selectedFloorId = null;
                      });
                      _loadProjectStructures();
                    }
                  },
                ),
              ],
            ),
          ),
        ),
        if (_feedback != null) ...[
          const SizedBox(height: 8),
          Card(
            color: Colors.green.withValues(alpha: 0.12),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Text(_feedback!, style: const TextStyle(fontSize: 13)),
            ),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 8),
          Card(
            color: Colors.red.withValues(alpha: 0.12),
            child: ListTile(
              title: Text(_error!, style: const TextStyle(fontSize: 13)),
              trailing: TextButton(
                onPressed: _loadProjectStructures,
                child: const Text('إعادة المحاولة'),
              ),
            ),
          ),
        ],
        if (_loading) ...[
          const SizedBox(height: 12),
          const Center(child: CircularProgressIndicator()),
        ],
        const SizedBox(height: 10),
        // Buildings Section
        Card(
          color: cardBg,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.business_outlined,
                        size: RpPalette.iconSize, color: iconColor),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'المباني (${_buildings.length})',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: RpPalette.gold,
                        foregroundColor: RpPalette.navy,
                        minimumSize: const Size(0, 40),
                      ),
                      onPressed: _loading ? null : () => _openBuildingDialog(),
                      icon: const Icon(Icons.add_outlined,
                          size: 18, color: RpPalette.navy),
                      label: const Text('إضافة مبنى'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (!_loading && _buildings.isEmpty)
                  const Text('لا توجد مبانٍ مسجلة في هذا المشروع بعد.')
                else
                  for (final b in _buildings)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      selected: b.buildingId == _selectedBuildingId,
                      leading: Icon(Icons.apartment_outlined,
                          size: RpPalette.iconSize, color: iconColor),
                      title: Text(b.name),
                      subtitle: Text(
                        'الطوابق المصرحة: ${b.floorsCount} · الحالة: ${b.status == 'active' ? 'نشط' : b.status == 'paused' ? 'متوقف' : 'مؤرشف'}',
                      ),
                      onTap: () => _selectBuilding(b.buildingId),
                      trailing: IconButton(
                        tooltip: 'تعديل المبنى',
                        icon: Icon(Icons.edit_outlined,
                            size: RpPalette.iconSize, color: iconColor),
                        onPressed: () => _openBuildingDialog(existing: b),
                      ),
                    ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        // Floors Section
        Card(
          color: cardBg,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.layers_outlined,
                        size: RpPalette.iconSize, color: iconColor),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'الطوابق (${_floors.length})',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 40),
                      ),
                      onPressed: _loading || _selectedBuildingId == null
                          ? null
                          : () => _openFloorDialog(),
                      icon: Icon(Icons.add_outlined, size: 18, color: iconColor),
                      label: const Text('إضافة طابق'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (_selectedBuildingId == null)
                  const Text('اختر مبنى لعرض طوابقه.')
                else if (!_loading && _floors.isEmpty)
                  const Text('لا توجد طوابق مسجلة لهذا المبنى بعد.')
                else
                  for (final f in _floors)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      selected: f.floorId == _selectedFloorId,
                      leading: Icon(Icons.layers_outlined,
                          size: RpPalette.iconSize, color: iconColor),
                      title: Text(f.label),
                      subtitle: Text('رقم الطابق: ${f.floorNumber}'),
                      onTap: () => _selectFloor(
                        _selectedFloorId == f.floorId ? null : f.floorId,
                      ),
                      trailing: IconButton(
                        tooltip: 'تعديل الطابق',
                        icon: Icon(Icons.edit_outlined,
                            size: RpPalette.iconSize, color: iconColor),
                        onPressed: () => _openFloorDialog(existing: f),
                      ),
                    ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        // Units Section
        Card(
          color: cardBg,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.meeting_room_outlined,
                        size: RpPalette.iconSize, color: iconColor),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'الوحدات السكنية (${_units.length})',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: RpPalette.gold,
                        foregroundColor: RpPalette.navy,
                        minimumSize: const Size(0, 40),
                      ),
                      onPressed: _loading ||
                              _selectedBuildingId == null ||
                              _floors.isEmpty
                          ? null
                          : () => _openUnitDialog(),
                      icon: const Icon(Icons.add_outlined,
                          size: 18, color: RpPalette.navy),
                      label: const Text('إضافة وحدة'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (!_loading && _units.isEmpty)
                  const Text('لا توجد وحدات مسجلة ضمن النطاق المحدد.')
                else
                  for (final u in _units)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.meeting_room_outlined,
                          size: RpPalette.iconSize, color: iconColor),
                      title: Text(
                        'وحدة ${u.unitNumber} · ${RpLabels.unitType(u.unitType)}',
                      ),
                      subtitle: Text(
                        '${u.grossArea} م² · ${u.price.toStringAsFixed(0)} د.ع · ${RpLabels.unitStatus(u.status)}',
                      ),
                      onTap: () => _showUnitDetails(u),
                      trailing: Wrap(
                        spacing: 4,
                        children: [
                          IconButton(
                            tooltip: 'تفاصيل الوحدة',
                            icon: Icon(Icons.info_outline,
                                size: RpPalette.iconSize, color: iconColor),
                            onPressed: () => _showUnitDetails(u),
                          ),
                          IconButton(
                            tooltip: 'تعديل الوحدة',
                            icon: Icon(Icons.edit_outlined,
                                size: RpPalette.iconSize, color: iconColor),
                            onPressed: () => _openUnitDialog(existing: u),
                          ),
                        ],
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

class _BuildingFormDialog extends StatefulWidget {
  const _BuildingFormDialog({required this.projectId, this.existing});
  final String projectId;
  final RpBuilding? existing;

  @override
  State<_BuildingFormDialog> createState() => _BuildingFormDialogState();
}

class _BuildingFormDialogState extends State<_BuildingFormDialog> {
  late final _nameCtrl = TextEditingController(text: widget.existing?.name ?? '');
  late final _floorsCtrl = TextEditingController(
    text: widget.existing != null && widget.existing!.floorsCount > 0
        ? '${widget.existing!.floorsCount}'
        : '',
  );
  late String _status = widget.existing?.status ?? 'active';
  String? _err;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _floorsCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final existing = widget.existing;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Text(existing == null ? 'إضافة مبنى' : 'تعديل مبنى'),
        content: SizedBox(
          width: 400,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(labelText: 'اسم المبنى *'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _floorsCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'عدد الطوابق'),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _status,
                  decoration: const InputDecoration(labelText: 'الحالة'),
                  items: const [
                    DropdownMenuItem(value: 'active', child: Text('نشط')),
                    DropdownMenuItem(value: 'paused', child: Text('متوقف')),
                    DropdownMenuItem(value: 'archived', child: Text('مؤرشف')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _status = v);
                  },
                ),
                if (_err != null) ...[
                  const SizedBox(height: 8),
                  Text(_err!,
                      style: const TextStyle(
                          color: Colors.redAccent, fontSize: 12)),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: RpPalette.gold,
              foregroundColor: RpPalette.navy,
            ),
            onPressed: () {
              final name = _nameCtrl.text.trim();
              if (name.isEmpty) {
                setState(() => _err = 'يرجى إدخال اسم المبنى.');
                return;
              }
              Navigator.pop(context, {
                'entityType': 'building',
                'projectId': widget.projectId,
                if (existing != null) 'buildingId': existing.buildingId,
                if (existing?.updatedAtMs != null)
                  'expectedUpdatedAtMs': existing!.updatedAtMs,
                'name': name,
                'floorsCount': int.tryParse(_floorsCtrl.text.trim()) ??
                    (existing?.floorsCount ?? 0),
                'status': _status,
              });
            },
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
  }
}

class _FloorFormDialog extends StatefulWidget {
  const _FloorFormDialog({
    required this.projectId,
    required this.buildingId,
    this.existing,
  });
  final String projectId;
  final String buildingId;
  final RpFloor? existing;

  @override
  State<_FloorFormDialog> createState() => _FloorFormDialogState();
}

class _FloorFormDialogState extends State<_FloorFormDialog> {
  late final _numCtrl = TextEditingController(
    text: widget.existing != null ? '${widget.existing!.floorNumber}' : '',
  );
  late final _labelCtrl =
      TextEditingController(text: widget.existing?.label ?? '');
  String? _err;

  @override
  void dispose() {
    _numCtrl.dispose();
    _labelCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final existing = widget.existing;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Text(existing == null ? 'إضافة طابق' : 'تعديل طابق'),
        content: SizedBox(
          width: 400,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: _numCtrl,
                  keyboardType: const TextInputType.numberWithOptions(signed: true),
                  decoration: const InputDecoration(
                    labelText: 'رقم الطابق *',
                    helperText: 'مثال: 0 للأرضي، -1 للسرداب',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _labelCtrl,
                  decoration: const InputDecoration(
                      labelText: 'تسمية الطابق (اختياري)'),
                ),
                if (_err != null) ...[
                  const SizedBox(height: 8),
                  Text(_err!,
                      style: const TextStyle(
                          color: Colors.redAccent, fontSize: 12)),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: RpPalette.gold,
              foregroundColor: RpPalette.navy,
            ),
            onPressed: () {
              final floorNum = int.tryParse(_numCtrl.text.trim());
              if (floorNum == null) {
                setState(() => _err = 'يرجى إدخال رقم طابق صحيح.');
                return;
              }
              final label = _labelCtrl.text.trim().isEmpty
                  ? 'الطابق $floorNum'
                  : _labelCtrl.text.trim();
              Navigator.pop(context, {
                'entityType': 'floor',
                'projectId': widget.projectId,
                'buildingId': widget.buildingId,
                if (existing != null) 'floorId': existing.floorId,
                if (existing?.updatedAtMs != null)
                  'expectedUpdatedAtMs': existing!.updatedAtMs,
                'floorNumber': floorNum,
                'label': label,
              });
            },
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
  }
}

class _UnitFormDialog extends StatefulWidget {
  const _UnitFormDialog({
    required this.projectId,
    required this.buildingId,
    required this.floorId,
    this.existing,
  });
  final String projectId;
  final String buildingId;
  final String floorId;
  final RpUnit? existing;

  @override
  State<_UnitFormDialog> createState() => _UnitFormDialogState();
}

class _UnitFormDialogState extends State<_UnitFormDialog> {
  static const _editableStatuses = [
    'available',
    'paused',
    'unlisted',
    'reserved',
    'under_sale',
    'sold',
  ];

  final _picker = ImagePicker();
  late final _numCtrl =
      TextEditingController(text: widget.existing?.unitNumber ?? '');
  late final _areaCtrl = TextEditingController(
    text: widget.existing != null && widget.existing!.grossArea > 0
        ? '${widget.existing!.grossArea}'
        : '',
  );
  late final _netAreaCtrl = TextEditingController(
    text: widget.existing != null && widget.existing!.netArea > 0
        ? '${widget.existing!.netArea}'
        : '',
  );
  late final _priceCtrl = TextEditingController(
    text: widget.existing != null && widget.existing!.price > 0
        ? '${widget.existing!.price}'
        : '',
  );
  late final _bedroomsCtrl = TextEditingController(
    text: '${widget.existing?.bedrooms ?? 0}',
  );
  late final _bathroomsCtrl = TextEditingController(
    text: '${widget.existing?.bathrooms ?? 0}',
  );
  late final _livingRoomsCtrl = TextEditingController(
    text: '${widget.existing?.livingRooms ?? 1}',
  );
  late final _orientationCtrl =
      TextEditingController(text: widget.existing?.orientation ?? '');
  late final _paymentPlanCtrl =
      TextEditingController(text: widget.existing?.paymentPlan ?? '');
  late final _descCtrl =
      TextEditingController(text: widget.existing?.description ?? '');
  late String _unitType = widget.existing?.unitType ?? 'apartment';
  late String _status = _editableStatuses.contains(widget.existing?.status)
      ? widget.existing!.status
      : 'available';
  late bool _balcony = widget.existing?.balcony ?? false;
  late bool _parking = widget.existing?.parking ?? false;
  late final List<String> _images = List<String>.from(widget.existing?.images ?? []);
  final Set<String> _newlyUploadedUrls = <String>{};
  final Set<String> _removedExistingUrls = <String>{};
  bool _uploading = false;
  int? _busyImageIndex;
  bool _submitting = false;
  String? _err;

  @override
  void dispose() {
    _numCtrl.dispose();
    _areaCtrl.dispose();
    _netAreaCtrl.dispose();
    _priceCtrl.dispose();
    _bedroomsCtrl.dispose();
    _bathroomsCtrl.dispose();
    _livingRoomsCtrl.dispose();
    _orientationCtrl.dispose();
    _paymentPlanCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  InputDecoration _unitDec(String label, {String? helperText}) =>
      InputDecoration(
        labelText: label,
        helperText: helperText,
        floatingLabelBehavior: FloatingLabelBehavior.always,
        labelStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
        floatingLabelStyle:
            const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        isDense: true,
      );

  Future<String?> _uploadUnitPhotoFile(File file, int idx) async {
    final unitScope = (widget.existing?.unitId.isNotEmpty == true)
        ? widget.existing!.unitId
        : 'draft';
    final ts = DateTime.now().millisecondsSinceEpoch;
    final objectPath =
        'rp_media/${widget.projectId}/units/${unitScope}_${ts}_$idx.jpg';
    final ref = BookingStorageResolver.refFor(objectPath);
    await ref.putFile(
      file,
      SettableMetadata(contentType: 'image/jpeg'),
    );
    final url = await ref.getDownloadURL();
    return url.trim();
  }

  Future<void> _pickAndUploadPhotos() async {
    if (_uploading || _submitting) return;
    try {
      setState(() {
        _uploading = true;
        _err = null;
      });
      final picked = await _picker.pickMultiImage(imageQuality: 85);
      if (picked.isEmpty) return;
      final uploaded = <String>[];
      int failedCount = 0;
      for (var i = 0; i < picked.length; i++) {
        try {
          final url = await _uploadUnitPhotoFile(File(picked[i].path), i);
          if (url != null && url.startsWith('https://')) {
            uploaded.add(url);
            _newlyUploadedUrls.add(url);
          } else {
            failedCount++;
          }
        } catch (_) {
          failedCount++;
        }
      }
      if (!mounted) return;
      if (uploaded.isNotEmpty) {
        setState(() => _images.addAll(uploaded));
      }
      if (failedCount > 0) {
        setState(() => _err = uploaded.isEmpty
            ? 'تعذر رفع الصور المحددة، يرجى التحقق من الاتصال والمحاولة مجدداً.'
            : 'تم رفع ${uploaded.length} صورة وتعذر رفع $failedCount صورة دون فقدان الصور السابقة.');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _err = 'تعذر اختيار أو رفع الصور، يمكنك المحاولة مجدداً.');
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _replacePhotoAt(int index) async {
    if (_uploading || _submitting || index < 0 || index >= _images.length) return;
    try {
      setState(() {
        _uploading = true;
        _busyImageIndex = index;
        _err = null;
      });
      final picked = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
      );
      if (picked == null) return;
      final newUrl = await _uploadUnitPhotoFile(File(picked.path), index);
      if (!mounted) return;
      if (newUrl == null || !newUrl.startsWith('https://')) {
        setState(() => _err = 'تعذر استبدال الصورة؛ تم الاحتفاظ بالصورة الحالية.');
        return;
      }
      final oldUrl = _images[index];
      _newlyUploadedUrls.add(newUrl);
      setState(() => _images[index] = newUrl);
      if (_newlyUploadedUrls.contains(oldUrl)) {
        _newlyUploadedUrls.remove(oldUrl);
        await _RpStructureManagementViewState._safeDeleteUnitStorageUrl(
            oldUrl, widget.projectId);
      } else {
        _removedExistingUrls.add(oldUrl);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _err = 'تعذر استبدال الصورة؛ تم الاحتفاظ بالصورة الحالية.');
      }
    } finally {
      if (mounted) {
        setState(() {
          _uploading = false;
          _busyImageIndex = null;
        });
      }
    }
  }

  Future<void> _removePhotoAt(int index) async {
    if (_uploading || _submitting || index < 0 || index >= _images.length) return;
    final removed = _images[index];
    setState(() => _images.removeAt(index));
    if (_newlyUploadedUrls.contains(removed)) {
      _newlyUploadedUrls.remove(removed);
      await _RpStructureManagementViewState._safeDeleteUnitStorageUrl(
          removed, widget.projectId);
    } else {
      _removedExistingUrls.add(removed);
    }
  }

  Future<void> _cancelAndCleanup() async {
    for (final url in List<String>.from(_newlyUploadedUrls)) {
      await _RpStructureManagementViewState._safeDeleteUnitStorageUrl(
          url, widget.projectId);
    }
    if (mounted) Navigator.pop(context);
  }

  void _moveImage(int index, int delta) {
    final next = index + delta;
    if (next < 0 || next >= _images.length) return;
    setState(() {
      final item = _images.removeAt(index);
      _images.insert(next, item);
    });
  }

  @override
  Widget build(BuildContext context) {
    final existing = widget.existing;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 18),
        contentPadding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
        title: Text(
          existing == null ? 'إضافة وحدة سكنية' : 'تعديل وحدة سكنية',
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: SizedBox(
            width: double.maxFinite,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isCompact = constraints.maxWidth < 360;
                final isWide = constraints.maxWidth >= 420;
                return SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 6),
                      TextField(
                        controller: _numCtrl,
                        decoration: _unitDec('رقم الوحدة *'),
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _unitType,
                        decoration: _unitDec('نوع الوحدة'),
                        items: const [
                          DropdownMenuItem(value: 'apartment', child: Text('شقة')),
                          DropdownMenuItem(value: 'villa', child: Text('فيلا')),
                          DropdownMenuItem(value: 'house', child: Text('منزل')),
                          DropdownMenuItem(value: 'land', child: Text('أرض')),
                          DropdownMenuItem(
                              value: 'shop', child: Text('محل تجاري')),
                          DropdownMenuItem(value: 'office', child: Text('مكتب')),
                          DropdownMenuItem(
                              value: 'other', child: Text('أخرى / مخصص')),
                        ],
                        onChanged: (v) {
                          if (v != null) setState(() => _unitType = v);
                        },
                      ),
                      const SizedBox(height: 10),
                      if (isCompact) ...[
                        TextField(
                          controller: _areaCtrl,
                          keyboardType: TextInputType.number,
                          decoration: _unitDec('المساحة الإجمالية (م²)'),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _netAreaCtrl,
                          keyboardType: TextInputType.number,
                          decoration: _unitDec('المساحة الصافية (م²)'),
                        ),
                      ] else
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _areaCtrl,
                                keyboardType: TextInputType.number,
                                decoration: _unitDec('المساحة الإجمالية (م²)'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                controller: _netAreaCtrl,
                                keyboardType: TextInputType.number,
                                decoration: _unitDec('المساحة الصافية (م²)'),
                              ),
                            ),
                          ],
                        ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _bedroomsCtrl,
                              keyboardType: TextInputType.number,
                              decoration: _unitDec('غرف النوم'),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: TextField(
                              controller: _bathroomsCtrl,
                              keyboardType: TextInputType.number,
                              decoration: _unitDec('الحمامات'),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: TextField(
                              controller: _livingRoomsCtrl,
                              keyboardType: TextInputType.number,
                              decoration: _unitDec('الصالات'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _priceCtrl,
                        keyboardType: TextInputType.number,
                        decoration: _unitDec('السعر (د.ع)'),
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _status,
                        decoration: _unitDec('حالة الوحدة'),
                        items: [
                          for (final s in _editableStatuses)
                            DropdownMenuItem(
                              value: s,
                              child: Text(RpLabels.unitStatus(s)),
                            ),
                        ],
                        onChanged: (v) {
                          if (v != null) setState(() => _status = v);
                        },
                      ),
                      const SizedBox(height: 10),
                      if (isWide)
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _orientationCtrl,
                                decoration: _unitDec('الواجهة / الإطلالة'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                controller: _paymentPlanCtrl,
                                decoration: _unitDec('خطة الدفع'),
                              ),
                            ),
                          ],
                        )
                      else ...[
                        TextField(
                          controller: _orientationCtrl,
                          decoration: _unitDec('الواجهة / الإطلالة'),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _paymentPlanCtrl,
                          decoration: _unitDec('خطة الدفع'),
                        ),
                      ],
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          FilterChip(
                            label: const Text('شرفة'),
                            selected: _balcony,
                            onSelected: (v) => setState(() => _balcony = v),
                          ),
                          FilterChip(
                            label: const Text('موقف سيارة'),
                            selected: _parking,
                            onSelected: (v) => setState(() => _parking = v),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _descCtrl,
                        maxLines: 3,
                        decoration: _unitDec('وصف الوحدة (اختياري)'),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'صور الوحدة (${_images.length})',
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 13),
                          ),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                                minimumSize: const Size(0, 40)),
                            onPressed: _uploading ? null : _pickAndUploadPhotos,
                            icon: _uploading
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2),
                                  )
                                : const Icon(
                                    Icons.add_photo_alternate_outlined,
                                    size: 16),
                            label:
                                Text(_uploading ? 'جاري الرفع...' : 'إضافة صور'),
                          ),
                        ],
                      ),
                      if (_images.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        SizedBox(
                          height: 152,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: _images.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(width: 10),
                            itemBuilder: (_, i) {
                              final isDark = Theme.of(context).brightness ==
                                  Brightness.dark;
                              final busy = _busyImageIndex == i;
                              return Container(
                                width: 148,
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(0xFF1E293B)
                                      : RpPalette.pearl,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: isDark
                                        ? Colors.white24
                                        : RpPalette.navy.withValues(alpha: 0.14),
                                  ),
                                ),
                                child: Column(
                                  children: [
                                    SizedBox(
                                      height: 98,
                                      width: 148,
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          ClipRRect(
                                            borderRadius:
                                                const BorderRadius.vertical(
                                              top: Radius.circular(11),
                                            ),
                                            child: Image.network(
                                              _images[i],
                                              fit: BoxFit.cover,
                                              errorBuilder: (_, __, ___) =>
                                                  Container(
                                                color: Colors.black12,
                                                child: const Icon(
                                                    Icons.broken_image_outlined),
                                              ),
                                            ),
                                          ),
                                          Positioned(
                                            top: 4,
                                            right: 4,
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 2),
                                              decoration: BoxDecoration(
                                                color: RpPalette.navy
                                                    .withValues(alpha: 0.78),
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                              ),
                                              child: Text(
                                                '${i + 1}',
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ),
                                          ),
                                          if (_images.length > 1)
                                            Positioned(
                                              bottom: 4,
                                              left: 4,
                                              right: 4,
                                              child: Row(
                                                mainAxisAlignment:
                                                    MainAxisAlignment
                                                        .spaceBetween,
                                                children: [
                                                  if (i > 0)
                                                    InkWell(
                                                      onTap: _uploading
                                                          ? null
                                                          : () =>
                                                              _moveImage(i, -1),
                                                      child: Container(
                                                        padding:
                                                            const EdgeInsets
                                                                .all(3),
                                                        decoration:
                                                            const BoxDecoration(
                                                          color: Colors.black54,
                                                          shape:
                                                              BoxShape.circle,
                                                        ),
                                                        child: const Icon(
                                                            Icons.chevron_right,
                                                            size: 16,
                                                            color:
                                                                Colors.white),
                                                      ),
                                                    )
                                                  else
                                                    const SizedBox(width: 22),
                                                  if (i < _images.length - 1)
                                                    InkWell(
                                                      onTap: _uploading
                                                          ? null
                                                          : () =>
                                                              _moveImage(i, 1),
                                                      child: Container(
                                                        padding:
                                                            const EdgeInsets
                                                                .all(3),
                                                        decoration:
                                                            const BoxDecoration(
                                                          color: Colors.black54,
                                                          shape:
                                                              BoxShape.circle,
                                                        ),
                                                        child: const Icon(
                                                            Icons.chevron_left,
                                                            size: 16,
                                                            color:
                                                                Colors.white),
                                                      ),
                                                    )
                                                  else
                                                    const SizedBox(width: 22),
                                                ],
                                              ),
                                            ),
                                          if (busy)
                                            Container(
                                              decoration: const BoxDecoration(
                                                color: Colors.black45,
                                                borderRadius:
                                                    BorderRadius.vertical(
                                                  top: Radius.circular(11),
                                                ),
                                              ),
                                              child: const Center(
                                                child: SizedBox(
                                                  width: 22,
                                                  height: 22,
                                                  child:
                                                      CircularProgressIndicator(
                                                    strokeWidth: 2.5,
                                                    color: Colors.white,
                                                  ),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    SizedBox(
                                      height: 50,
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceEvenly,
                                        children: [
                                          IconButton(
                                            key: ValueKey(
                                                'rp_unit_img_replace_$i'),
                                            tooltip: 'استبدال الصورة',
                                            constraints: const BoxConstraints(
                                              minWidth: 48,
                                              minHeight: 48,
                                            ),
                                            padding: EdgeInsets.zero,
                                            icon: Icon(
                                              Icons.swap_horiz_rounded,
                                              size: 22,
                                              color: isDark
                                                  ? RpPalette.gold
                                                  : RpPalette.navy,
                                            ),
                                            onPressed: _uploading || _submitting
                                                ? null
                                                : () => _replacePhotoAt(i),
                                          ),
                                          Container(
                                            width: 1,
                                            height: 24,
                                            color: isDark
                                                ? Colors.white24
                                                : Colors.black12,
                                          ),
                                          IconButton(
                                            key: ValueKey(
                                                'rp_unit_img_delete_$i'),
                                            tooltip: 'حذف الصورة',
                                            constraints: const BoxConstraints(
                                              minWidth: 48,
                                              minHeight: 48,
                                            ),
                                            padding: EdgeInsets.zero,
                                            icon: const Icon(
                                              Icons.delete_outline_rounded,
                                              size: 22,
                                              color: Colors.redAccent,
                                            ),
                                            onPressed: _uploading || _submitting
                                                ? null
                                                : () => _removePhotoAt(i),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                      if (_err != null) ...[
                        const SizedBox(height: 8),
                        Text(_err!,
                            style: const TextStyle(
                                color: Colors.redAccent, fontSize: 12)),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: (_uploading || _submitting) ? null : _cancelAndCleanup,
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: RpPalette.gold,
              foregroundColor: RpPalette.navy,
              minimumSize: const Size(84, 42),
            ),
            onPressed: (_uploading || _submitting)
                ? null
                : () {
                    final unitNumber = _numCtrl.text.trim();
                    if (unitNumber.isEmpty) {
                      setState(() => _err = 'يرجى إدخال رقم الوحدة.');
                      return;
                    }
                    final grossArea = _areaCtrl.text.trim().isEmpty
                        ? (existing?.grossArea ?? 0.0)
                        : double.tryParse(_areaCtrl.text.trim());
                    final netArea = _netAreaCtrl.text.trim().isEmpty
                        ? (existing?.netArea ?? 0.0)
                        : double.tryParse(_netAreaCtrl.text.trim());
                    final price = _priceCtrl.text.trim().isEmpty
                        ? (existing?.price ?? 0.0)
                        : double.tryParse(_priceCtrl.text.trim());
                    final bedrooms = _bedroomsCtrl.text.trim().isEmpty
                        ? (existing?.bedrooms ?? 0)
                        : int.tryParse(_bedroomsCtrl.text.trim());
                    final bathrooms = _bathroomsCtrl.text.trim().isEmpty
                        ? (existing?.bathrooms ?? 0)
                        : int.tryParse(_bathroomsCtrl.text.trim());
                    final livingRooms = _livingRoomsCtrl.text.trim().isEmpty
                        ? (existing?.livingRooms ?? 1)
                        : int.tryParse(_livingRoomsCtrl.text.trim());
                    if (grossArea == null ||
                        grossArea < 0 ||
                        netArea == null ||
                        netArea < 0 ||
                        price == null ||
                        price < 0 ||
                        bedrooms == null ||
                        bedrooms < 0 ||
                        bathrooms == null ||
                        bathrooms < 0 ||
                        livingRooms == null ||
                        livingRooms < 0) {
                      setState(() => _err =
                          'يرجى إدخال قيم رقمية صحيحة غير سالبة للمساحة والسعر والغرف.');
                      return;
                    }
                    if (RpContactGuard.containsContactLeakage(_descCtrl.text)) {
                      setState(() => _err =
                          'يُمنع تضمين أرقام تواصل أو روابط خارجية في بيانات الوحدة.');
                      return;
                    }
                    final validImages = _images
                        .where((u) => u.trim().startsWith('https://'))
                        .toList();
                    if (validImages.length != _images.length) {
                      setState(() => _err =
                          'توجد روابط صور غير صالحة؛ يرجى إزالتها قبل الحفظ.');
                      return;
                    }
                    setState(() => _submitting = true);
                    Navigator.pop(context, {
                      'entityType': 'unit',
                      'projectId': widget.projectId,
                      'buildingId': widget.buildingId,
                      'floorId': widget.floorId,
                      if (existing != null) 'unitId': existing.unitId,
                      if (existing?.updatedAtMs != null)
                        'expectedUpdatedAtMs': existing!.updatedAtMs,
                      'unitNumber': unitNumber,
                      'unitType': _unitType,
                      'description': _descCtrl.text.trim(),
                      'grossArea': grossArea,
                      'netArea': netArea,
                      'bedrooms': bedrooms,
                      'bathrooms': bathrooms,
                      'livingRooms': livingRooms,
                      'kitchens': existing?.kitchens ?? 1,
                      'balcony': _balcony,
                      'parking': _parking,
                      'orientation': _orientationCtrl.text.trim(),
                      'floorPlanUrl': existing?.floorPlanUrl ?? '',
                      'images': validImages,
                      '_removedStorageUrls': _removedExistingUrls.toList(),
                      'price': price,
                      'paymentPlan': _paymentPlanCtrl.text.trim(),
                      'deliveryDate': existing?.deliveryDate ?? '',
                      'status': _status,
                    });
                  },
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
  }
}
