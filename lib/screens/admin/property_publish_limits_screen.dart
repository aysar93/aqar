import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

/// Admin Dashboard screen to centrally manage daily & active property publish
/// limits for regular users while keeping real-estate offices 100% exempt.
class PropertyPublishLimitsScreen extends StatefulWidget {
  const PropertyPublishLimitsScreen({super.key, this.callOverride});

  final Future<Map<String, dynamic>> Function(
    String name,
    Map<String, dynamic> payload,
  )? callOverride;

  @override
  State<PropertyPublishLimitsScreen> createState() =>
      _PropertyPublishLimitsScreenState();
}

class _PropertyPublishLimitsScreenState
    extends State<PropertyPublishLimitsScreen> {
  static const _gold = Color(0xFFC5A16B);
  static const _presets = <int?>[null, 1, 2, 3, 5];

  bool _loading = true;
  bool _saving = false;
  String? _error;

  bool _globalEnabled = false;
  int? _globalDailyLimit;
  int? _globalActiveLimit;
  final TextEditingController _customDailyCtrl = TextEditingController();
  final TextEditingController _customActiveCtrl = TextEditingController();
  final TextEditingController _userSearchCtrl = TextEditingController();
  final FocusNode _userSearchFocus = FocusNode();

  List<Map<String, dynamic>> _overrides = const [];
  List<Map<String, dynamic>> _auditLogs = const [];
  List<Map<String, dynamic>> _userSearchResults = const [];
  bool _searchingUsers = false;

  Future<Map<String, dynamic>> _call(
    String name, [
    Map<String, dynamic> payload = const {},
  ]) async {
    final override = widget.callOverride;
    if (override != null) return override(name, payload);
    final res = await FirebaseFunctions.instance.httpsCallable(name).call(payload);
    if (res.data is Map) return Map<String, dynamic>.from(res.data as Map);
    return {};
  }

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _customDailyCtrl.dispose();
    _customActiveCtrl.dispose();
    _userSearchCtrl.dispose();
    _userSearchFocus.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _call('adminGetPublishLimits');
      final global = Map<String, dynamic>.from(data['globalPolicy'] as Map? ?? {});
      if (!mounted) return;
      setState(() {
        _globalEnabled = global['enabled'] == true;
        _globalDailyLimit = (global['dailyLimit'] as num?)?.toInt();
        _globalActiveLimit = (global['activeLimit'] as num?)?.toInt();
        _customDailyCtrl.text = _globalDailyLimit?.toString() ?? '';
        _customActiveCtrl.text = _globalActiveLimit?.toString() ?? '';
        _overrides = (data['overrides'] as List? ?? const [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        _auditLogs = (data['auditLogs'] as List? ?? const [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'تعذر تحميل إعدادات حدود النشر: $e';
      });
    }
  }

  Future<bool> _confirmAction(String title, String message) async {
    final res = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: FilledButton.styleFrom(backgroundColor: _gold),
              child: const Text('تأكيد الحفظ'),
            ),
          ],
        ),
      ),
    );
    return res == true;
  }

  Future<void> _saveGlobalPolicy() async {
    if (_saving) return;
    final parsedDaily = _customDailyCtrl.text.trim().isEmpty
        ? null
        : int.tryParse(_customDailyCtrl.text.trim());
    final parsedActive = _customActiveCtrl.text.trim().isEmpty
        ? null
        : int.tryParse(_customActiveCtrl.text.trim());
    if (_customDailyCtrl.text.trim().isNotEmpty &&
        (parsedDaily == null || parsedDaily < 1 || parsedDaily > 10000)) {
      _showSnack('الحد اليومي يجب أن يكون رقماً صحيحاً بين 1 و10000');
      return;
    }
    if (_customActiveCtrl.text.trim().isNotEmpty &&
        (parsedActive == null || parsedActive < 1 || parsedActive > 10000)) {
      _showSnack('الحد الأقصى للعقارات النشطة يجب أن يكون بين 1 و10000');
      return;
    }

    final ok = await _confirmAction(
      'حفظ السياسة العامة',
      _globalEnabled
          ? 'سيتم تطبيق السياسة العامة على جميع المستخدمين العاديين (المكاتب مستثناة بالكامل). هل تريد المتابعة؟'
          : 'سيتم إيقاف السياسة العامة مؤقتاً للمستخدمين العاديين. هل تريد المتابعة؟',
    );
    if (!ok) return;

    setState(() => _saving = true);
    try {
      await _call('adminUpdateGlobalPublishLimit', {
        'enabled': _globalEnabled,
        'dailyLimit': parsedDaily,
        'activeLimit': parsedActive,
      });
      await _loadData();
      _showSnack('تم حفظ السياسة العامة بنجاح');
    } catch (e) {
      _showSnack('فشل حفظ السياسة: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _searchUsers(String query) async {
    final trimmed = query.trim().toLowerCase();
    if (trimmed.length < 2) {
      setState(() => _userSearchResults = const []);
      return;
    }
    setState(() => _searchingUsers = true);
    try {
      final snap =
          await FirebaseFirestore.instance.collection('users').limit(40).get();
      final matches = snap.docs
          .map((d) => <String, dynamic>{'uid': d.id, ...d.data()})
          .where((u) {
        final name = (u['name'] ?? '').toString().toLowerCase();
        final phone = (u['phone'] ?? '').toString().toLowerCase();
        final email = (u['email'] ?? '').toString().toLowerCase();
        return name.contains(trimmed) ||
            phone.contains(trimmed) ||
            email.contains(trimmed) ||
            u['uid'].toString().toLowerCase().contains(trimmed);
      }).toList();
      if (mounted) setState(() => _userSearchResults = matches);
    } catch (_) {
      if (mounted) setState(() => _userSearchResults = const []);
    } finally {
      if (mounted) setState(() => _searchingUsers = false);
    }
  }

  Future<void> _openUserPolicyDialog(Map<String, dynamic> user) async {
    final uid = (user['uid'] ?? '').toString();
    final name = (user['name'] ?? 'مستخدم').toString();
    Map<String, dynamic>? quota;
    try {
      quota = await _call('getPropertyPublishQuota', {'targetUid': uid});
    } catch (_) {}

    if (!mounted) return;
    final existing = _overrides.firstWhere(
      (o) => o['uid'] == uid,
      orElse: () => const {},
    );
    bool unlimited = existing['unlimited'] == true;
    final dailyCtrl = TextEditingController(
      text: (existing['dailyLimit'] as num?)?.toString() ?? '',
    );
    final noteCtrl = TextEditingController(
      text: (existing['note'] ?? '').toString(),
    );

    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text('حد النشر: $name'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (quota != null) ...[
                    Text(
                      quota['isOfficeExempt'] == true
                          ? 'الحالة: حساب مكتب (مستثنى بالكامل من الحدود)'
                          : 'السياسة الحالية: ${quota['source'] == 'user_custom' ? 'مخصصة' : 'عامة'} • المستهلك اليوم: ${quota['dailyUsedCount']} • المتبقي: ${quota['dailyRemaining'] ?? 'غير محدود'}',
                      style: const TextStyle(fontSize: 12.5),
                    ),
                    const SizedBox(height: 12),
                  ],
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    value: unlimited,
                    title: const Text('بدون حد يومي (استثناء كامل)'),
                    onChanged: (v) => setLocal(() => unlimited = v),
                  ),
                  if (!unlimited) ...[
                    TextField(
                      controller: dailyCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'الحد اليومي المخصص',
                        hintText: 'مثال: 3',
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  TextField(
                    controller: noteCtrl,
                    decoration: const InputDecoration(
                      labelText: 'ملاحظة إدارية (اختياري)',
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              if (existing.isNotEmpty)
                TextButton(
                  onPressed: () => Navigator.pop(ctx, 'reset'),
                  child: const Text('إعادة للعامة'),
                ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'cancel'),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, 'save'),
                style: FilledButton.styleFrom(backgroundColor: _gold),
                child: const Text('حفظ'),
              ),
            ],
          ),
        ),
      ),
    );

    if (action == 'reset') {
      await _call('adminSetUserPublishLimit', {
        'targetUid': uid,
        'resetToGlobal': true,
      });
      await _loadData();
      _showSnack('تمت إعادة المستخدم إلى السياسة العامة');
    } else if (action == 'save') {
      final parsed = unlimited ? null : int.tryParse(dailyCtrl.text.trim());
      if (!unlimited && (parsed == null || parsed < 1 || parsed > 10000)) {
        _showSnack('أدخل عدداً صحيحاً بين 1 و10000 أو فعّل خيار بدون حد');
        return;
      }
      await _call('adminSetUserPublishLimit', {
        'targetUid': uid,
        'unlimited': unlimited,
        'dailyLimit': parsed,
        'note': noteCtrl.text.trim(),
      });
      await _loadData();
      _showSnack('تم تحديث الحد المخصص للمستخدم');
    }
    dailyCtrl.dispose();
    noteCtrl.dispose();
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
    final card = isDark ? const Color(0xFF1E293B) : Colors.white;
    final fg = isDark ? Colors.white : const Color(0xFF0F172A);
    final muted = fg.withValues(alpha: 0.65);

    return Directionality(
      textDirection: TextDirection.rtl,
      child: DefaultTabController(
        length: 3,
        child: Scaffold(
          backgroundColor: bg,
          appBar: AppBar(
            backgroundColor: bg,
            elevation: 0,
            title: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'إدارة حدود نشر العقارات',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700),
                ),
                Text(
                  'التحكم بالحدود اليومية والاستثناءات',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w400),
                ),
              ],
            ),
            bottom: TabBar(
              indicatorColor: _gold,
              labelColor: _gold,
              unselectedLabelColor: muted,
              labelStyle: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
              tabs: const [
                Tab(
                  icon: Icon(Icons.tune_outlined, size: 19),
                  text: 'السياسة العامة',
                ),
                Tab(
                  icon: Icon(Icons.people_outline, size: 19),
                  text: 'الاستثناءات',
                ),
                Tab(
                  icon: Icon(Icons.history_outlined, size: 19),
                  text: 'سجل التدقيق',
                ),
              ],
            ),
          ),
          body: _loading
              ? const Center(child: CircularProgressIndicator(color: _gold))
              : _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_error!, textAlign: TextAlign.center),
                            const SizedBox(height: 12),
                            OutlinedButton(
                              onPressed: _loadData,
                              child: const Text('إعادة المحاولة'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : TabBarView(
                      children: [
                        // Tab 1: Global Policy
                        ListView(
                          padding: const EdgeInsets.all(16),
                          children: [
                            // Compact Policy Summary Row (monochrome outline icons)
                            Row(
                              children: [
                                Expanded(
                                  child: _buildStatCard(
                                    card: card,
                                    fg: fg,
                                    muted: muted,
                                    icon: Icons.today_outlined,
                                    label: 'الحد اليومي',
                                    value: !_globalEnabled
                                        ? 'معطّل'
                                        : (_globalDailyLimit == null
                                            ? 'بدون حد'
                                            : '$_globalDailyLimit يومياً'),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _buildStatCard(
                                    card: card,
                                    fg: fg,
                                    muted: muted,
                                    icon: Icons.people_outline,
                                    label: 'الاستثناءات',
                                    value: '${_overrides.length}',
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _buildStatCard(
                                    card: card,
                                    fg: fg,
                                    muted: muted,
                                    icon: Icons.history_outlined,
                                    label: 'السجل',
                                    value: '${_auditLogs.length}',
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),

                            // Office exemption notice
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: card,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: fg.withValues(alpha: 0.08),
                                ),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(
                                    Icons.verified_user_outlined,
                                    size: 18,
                                    color: muted,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'حسابات المكاتب العقارية النشطة مستثناة بالكامل ولا تخضع لأي حد يومي أو نشط.',
                                      style: TextStyle(
                                        color: muted,
                                        fontSize: 12,
                                        height: 1.45,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),

                            // Global Policy Form Card
                            Material(
                              color: card,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                                side: BorderSide(
                                  color: fg.withValues(alpha: 0.08),
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    SwitchListTile.adaptive(
                                      contentPadding: EdgeInsets.zero,
                                      value: _globalEnabled,
                                      secondary: Icon(
                                        Icons.shield_outlined,
                                        color: muted,
                                        size: 22,
                                      ),
                                      title: Text(
                                        _globalEnabled
                                            ? 'السياسة العامة: مفعّلة'
                                            : 'السياسة العامة: معطّلة',
                                        style: TextStyle(
                                          color: fg,
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      subtitle: Wrap(
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        spacing: 6,
                                        runSpacing: 2,
                                        children: [
                                          Text(
                                            'الاحتساب بتوقيت بغداد',
                                            style: TextStyle(
                                              color: muted,
                                              fontSize: 12,
                                            ),
                                          ),
                                          Directionality(
                                            textDirection: TextDirection.ltr,
                                            child: Text(
                                              '(Asia/Baghdad)',
                                              style: TextStyle(
                                                color: muted,
                                                fontSize: 12,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      onChanged: (v) =>
                                          setState(() => _globalEnabled = v),
                                    ),
                                    const Divider(height: 22),

                                    // Quick-Select Dropdown Row
                                    Row(
                                      children: [
                                        Icon(
                                          Icons.bolt_outlined,
                                          size: 18,
                                          color: muted,
                                        ),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            'الاختيار السريع للحد اليومي',
                                            maxLines: 2,
                                            softWrap: true,
                                            style: TextStyle(
                                              color: fg,
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    PopupMenuButton<int?>(
                                      tooltip: 'اختر الحد اليومي',
                                      position: PopupMenuPosition.under,
                                      color: card,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                        side: BorderSide(
                                          color: fg.withValues(alpha: 0.12),
                                        ),
                                      ),
                                      onSelected: (value) {
                                        setState(() {
                                          _globalDailyLimit = value;
                                          _customDailyCtrl.text =
                                              value?.toString() ?? '';
                                        });
                                      },
                                      itemBuilder: (ctx) => _presets.map((p) {
                                        final isSelected =
                                            _globalDailyLimit == p;
                                        return PopupMenuItem<int?>(
                                          value: p,
                                          child: Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.spaceBetween,
                                            children: [
                                              Text(
                                                p == null
                                                    ? 'بدون حد'
                                                    : '$p يومياً',
                                                style: TextStyle(
                                                  color: fg,
                                                  fontSize: 13.5,
                                                  fontWeight: isSelected
                                                      ? FontWeight.w700
                                                      : FontWeight.w400,
                                                ),
                                              ),
                                              if (isSelected)
                                                Icon(
                                                  Icons.check_rounded,
                                                  size: 18,
                                                  color: _gold,
                                                ),
                                            ],
                                          ),
                                        );
                                      }).toList(),
                                      child: Container(
                                        width: double.infinity,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 12,
                                        ),
                                        decoration: BoxDecoration(
                                          borderRadius:
                                              BorderRadius.circular(12),
                                          border: Border.all(
                                            color: fg.withValues(alpha: 0.16),
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Expanded(
                                              child: Text(
                                                _presets.contains(
                                                        _globalDailyLimit)
                                                    ? (_globalDailyLimit == null
                                                        ? 'بدون حد'
                                                        : '$_globalDailyLimit يومياً')
                                                    : 'مخصص: $_globalDailyLimit يومياً',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: fg,
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                            Icon(
                                              Icons.keyboard_arrow_down_rounded,
                                              color: muted,
                                              size: 22,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 16),

                                    // Custom Daily Limit (full non-clipped label above field)
                                    _buildLabeledNumberField(
                                      fg: fg,
                                      muted: muted,
                                      icon: Icons.today_outlined,
                                      title: 'عدد مخصص يومياً (فارغ = بدون حد)',
                                      hint: 'مثال: 3',
                                      controller: _customDailyCtrl,
                                    ),
                                    const SizedBox(height: 14),

                                    // Max Active Properties Limit (full non-clipped label above field)
                                    _buildLabeledNumberField(
                                      fg: fg,
                                      muted: muted,
                                      icon: Icons.inventory_2_outlined,
                                      title:
                                          'الحد الأقصى للعقارات النشطة بالحساب (اختياري)',
                                      hint: 'اتركه فارغاً لبدون حد',
                                      controller: _customActiveCtrl,
                                    ),
                                    const SizedBox(height: 18),

                                    SizedBox(
                                      width: double.infinity,
                                      child: FilledButton.icon(
                                        onPressed:
                                            _saving ? null : _saveGlobalPolicy,
                                        style: FilledButton.styleFrom(
                                          backgroundColor: _gold,
                                          foregroundColor:
                                              const Color(0xFF0F172A),
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 14,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(12),
                                          ),
                                        ),
                                        icon: const Icon(
                                          Icons.save_outlined,
                                          size: 20,
                                        ),
                                        label: Text(
                                          _saving
                                              ? 'جارٍ الحفظ...'
                                              : 'حفظ السياسة العامة',
                                          style: const TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),

                        // Tab 2: Per-User Overrides & Search
                        Column(
                          children: [
                            Padding(
                              padding: const EdgeInsets.all(16),
                              child: TextField(
                                controller: _userSearchCtrl,
                                focusNode: _userSearchFocus,
                                onChanged: _searchUsers,
                                decoration: InputDecoration(
                                  hintText: 'ابحث باسم المستخدم أو الهاتف أو البريد',
                                  prefixIcon: Icon(
                                    Icons.search_rounded,
                                    color: muted,
                                  ),
                                  suffixIcon: _userSearchCtrl.text.isEmpty
                                      ? null
                                      : IconButton(
                                          onPressed: () {
                                            _userSearchCtrl.clear();
                                            setState(
                                              () => _userSearchResults = const [],
                                            );
                                            _userSearchFocus.requestFocus();
                                          },
                                          icon: const Icon(Icons.clear_rounded),
                                        ),
                                  filled: true,
                                  fillColor: card,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: BorderSide.none,
                                  ),
                                ),
                              ),
                            ),
                            if (_searchingUsers)
                              const LinearProgressIndicator(color: _gold),
                            Expanded(
                              child: ListView(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 16),
                                children: [
                                  if (_userSearchResults.isNotEmpty) ...[
                                    Text(
                                      'نتائج البحث',
                                      style: TextStyle(
                                        color: muted,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    ..._userSearchResults.map(
                                      (u) => Card(
                                        color: card,
                                        child: ListTile(
                                          title: Text(
                                            (u['name'] ?? 'مستخدم').toString(),
                                          ),
                                          subtitle: Text(
                                            (u['phone'] ?? u['email'] ?? u['uid'])
                                                .toString(),
                                          ),
                                          trailing: const Text('تعديل الحد'),
                                          onTap: () => _openUserPolicyDialog(u),
                                        ),
                                      ),
                                    ),
                                    const Divider(height: 24),
                                  ],
                                  Text(
                                    'الاستثناءات المخصصة (${_overrides.length})',
                                    style: TextStyle(
                                      color: muted,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  if (_overrides.isEmpty)
                                    const Padding(
                                      padding: EdgeInsets.all(16),
                                      child: Text(
                                        'لا توجد استثناءات مخصصة حالياً؛ جميع المستخدمين العاديين يخضعون للسياسة العامة.',
                                      ),
                                    )
                                  else
                                    ..._overrides.map(
                                      (o) => Card(
                                        color: card,
                                        child: ListTile(
                                          title: Text('UID: ${o['uid']}'),
                                          subtitle: Text(
                                            o['unlimited'] == true
                                                ? 'مخصص: بدون حد يومي'
                                                : 'مخصص: ${o['dailyLimit'] ?? 'حسب العامة'} يومياً',
                                          ),
                                          trailing: const Icon(
                                            Icons.edit_outlined,
                                            size: 20,
                                          ),
                                          onTap: () => _openUserPolicyDialog(
                                            {'uid': o['uid'], 'name': o['uid']},
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),

                        // Tab 3: Audit Logs
                        ListView.builder(
                          padding: const EdgeInsets.all(16),
                          itemCount: _auditLogs.length,
                          itemBuilder: (_, i) {
                            final log = _auditLogs[i];
                            return Card(
                              color: card,
                              margin: const EdgeInsets.only(bottom: 8),
                              child: ListTile(
                                leading: Icon(
                                  Icons.history_outlined,
                                  color: muted,
                                  size: 20,
                                ),
                                title: Text(
                                  (log['action'] ?? '').toString(),
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                subtitle: Text(
                                  'بواسطة: ${log['actorUid'] ?? '-'}'
                                  '${log['targetUid'] != null ? ' • الهدف: ${log['targetUid']}' : ''}',
                                  style: TextStyle(color: muted, fontSize: 12),
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
        ),
      ),
    );
  }

  Widget _buildStatCard({
    required Color card,
    required Color fg,
    required Color muted,
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: fg.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(icon, size: 15, color: muted),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: muted, fontSize: 11),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: fg,
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLabeledNumberField({
    required Color fg,
    required Color muted,
    required IconData icon,
    required String title,
    required String hint,
    required TextEditingController controller,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(icon, size: 17, color: muted),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                title,
                maxLines: 2,
                softWrap: true,
                style: TextStyle(
                  color: fg,
                  fontSize: 12.5,
                  height: 1.35,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          style: TextStyle(color: fg, fontSize: 14),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(color: muted, fontSize: 12.5),
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 12,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: fg.withValues(alpha: 0.16)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: fg.withValues(alpha: 0.16)),
            ),
          ),
        ),
      ],
    );
  }
}
