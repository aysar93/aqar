import '../../widgets/media_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../core/data/paged_query.dart';

import 'widgets/search_bar_widget.dart';
import '../../representatives/services/representative_service.dart';

class UsersManagementScreen extends StatefulWidget {
  const UsersManagementScreen({super.key});

  /// Central UI defense check synced with Firestore Rules & Backend (`account_functions.js`).
  static String? validateTargetAction({
    required String action,
    required String targetUid,
    required bool targetIsAdmin,
    bool targetIsSuperAdmin = false,
    bool actorIsSuperAdmin = false,
    String? actorUid,
  }) {
    if (actorUid != null && targetUid == actorUid) {
      return switch (action) {
        'delete' => 'لا يمكن حذف حسابك الإداري من هذه الشاشة',
        'promote_rep' => 'لا يمكن للمدير ترقية حسابه الشخصي إلى مندوب',
        _ => 'لا يمكن تعديل صلاحيات حسابك الإداري بنفسك',
      };
    }
    if (targetIsSuperAdmin) {
      return switch (action) {
        'delete' => 'حساب المدير الرئيسي محمي ولا يمكن حذفه',
        'promote_rep' => 'حساب المدير الرئيسي محمي ولا يمكن تحويله إلى مندوب',
        _ => 'حساب المدير الرئيسي محمي ولا يمكن سحب صلاحيته',
      };
    }
    if (action == 'revoke_admin') {
      if (!actorIsSuperAdmin) {
        return 'سحب صلاحية المدير متاح للمدير الرئيسي فقط';
      }
      return null;
    }
    if (action == 'set_admin' && !actorIsSuperAdmin) {
      return 'ترقية أو تعديل صلاحية المدير متاح للمدير الرئيسي فقط';
    }
    if (targetIsAdmin) {
      return switch (action) {
        'delete' => 'حسابات الإدارة محمية ولا يمكن حذف حساب مدير آخر',
        'promote_rep' => 'حسابات الإدارة محمية ولا يمكن تحويلها إلى مندوب',
        _ => 'حسابات الإدارة محمية ولا يمكن تغيير صلاحيتها عبر الإدارة الاعتيادية',
      };
    }
    return null;
  }

  @override
  State<UsersManagementScreen> createState() => _UsersManagementScreenState();
}

class _UsersManagementScreenState extends State<UsersManagementScreen> {
  late final Query<Map<String, dynamic>> _usersQuery;
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _completeUsers;
  ({int total, int admins})? _totals;
  final _pageKey = GlobalKey<PagedQueryBuilderState<Map<String, dynamic>>>();
  String? get _currentUid => FirebaseAuth.instance.currentUser?.uid;
  bool _currentUserIsSuperAdmin = false;

  Future<void> _loadCurrentActorPrivileges() async {
    final uid = _currentUid;
    if (uid == null) return;
    try {
      final doc = await FirebaseFirestore.instance.doc('users/$uid').get();
      final data = doc.data();
      final token = await FirebaseAuth.instance.currentUser?.getIdTokenResult();
      final claims = token?.claims ?? const <String, dynamic>{};
      final isSuper = data?['isBlocked'] != true &&
          data?['isAdmin'] == true &&
          (data?['isSuperAdmin'] == true ||
              claims['superAdmin'] == true ||
              claims['isSuperAdmin'] == true);
      if (mounted && isSuper != _currentUserIsSuperAdmin) {
        setState(() => _currentUserIsSuperAdmin = isSuper);
      }
    } catch (_) {}
  }

  Future<void> _promoteToRepresentative(
    QueryDocumentSnapshot<Map<String, dynamic>> user,
  ) async {
    final data = user.data();
    final denial = UsersManagementScreen.validateTargetAction(
      action: 'promote_rep',
      targetUid: user.id,
      targetIsAdmin: data['isAdmin'] == true,
      actorUid: _currentUid,
    );
    if (denial != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(denial),
        ),
      );
      return;
    }
    final name = (data['name'] ?? data['email'] ?? user.id).toString();
    final targetCtrl = TextEditingController(text: '30');
    final areasCtrl = TextEditingController(text: 'ramadi');
    final notesCtrl = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('ترقية إلى مندوب',
              style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'سيتم ترقية الحساب ($name) بنفس المعرف الأصلي (Firebase UID) دون إنشاء حساب جديد.',
                  style: const TextStyle(fontFamily: 'Cairo', fontSize: 12.5),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: areasCtrl,
                  decoration: const InputDecoration(
                    labelText: 'منطقة العمل (مثل: ramadi أو fallujah)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: targetCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'الهدف الشهري (أنشطة منشورة)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: notesCtrl,
                  decoration: const InputDecoration(
                    labelText: 'ملاحظات إدارية (اختياري)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('تأكيد الترقية'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) {
      targetCtrl.dispose();
      areasCtrl.dispose();
      notesCtrl.dispose();
      return;
    }
    setState(() => _busy = true);
    try {
      final areas = areasCtrl.text
          .split(',')
          .map((e) => e.trim().toLowerCase())
          .where((e) => e.isNotEmpty)
          .toList();
      final res = await RepresentativeService().promoteUserToRepresentative(
        userId: user.id,
        assignedAreas: areas.isEmpty ? const ['ramadi'] : areas,
        monthlyTarget: int.tryParse(targetCtrl.text.trim()) ?? 30,
        notes: notesCtrl.text.trim(),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'تمت الترقية إلى مندوب بنجاح — كود الإحالة: ${res['representativeCode']}',
              style: const TextStyle(fontFamily: 'Cairo'),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('تعذرت الترقية: $e',
                style: const TextStyle(fontFamily: 'Cairo')),
          ),
        );
      }
    } finally {
      targetCtrl.dispose();
      areasCtrl.dispose();
      notesCtrl.dispose();
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _usersQuery = FirebaseFirestore.instance
        .collection('users')
        .orderBy('createdAt', descending: true);
    _completeUsers = _usersQuery.snapshots();
    _loadCurrentActorPrivileges();
    _refreshTotals();
  }

  Future<void> _refreshTotals() async {
    try {
      final counts = await Future.wait([
        _usersQuery.count().get(),
        FirebaseFirestore.instance
            .collection('users')
            .where('isAdmin', isEqualTo: true)
            .count()
            .get(),
      ]);
      if (mounted) {
        setState(() => _totals =
            (total: counts[0].count ?? 0, admins: counts[1].count ?? 0));
      }
    } catch (e) {
      debugPrint('Admin users summary: $e');
    }
  }

  Widget _usersBuilder(
      Widget Function(
              BuildContext, AsyncSnapshot<QuerySnapshot<Map<String, dynamic>>>)
          builder) {
    // Substring search and legacy missing isAdmin fields retain complete results.
    if (_search.isNotEmpty || _filter != 'all') {
      return StreamBuilder(stream: _completeUsers, builder: builder);
    }
    return PagedQueryBuilder(
        key: _pageKey, query: _usersQuery, pageSize: 30, builder: builder);
  }

  static const _gold = Color(0xffC5A16B);
  bool get _isDark => Theme.of(context).brightness == Brightness.dark;
  Color get _bg => _isDark ? const Color(0xff0F172A) : const Color(0xFFF8FAFC);
  Color get _card => _isDark ? const Color(0xff1E293B) : Colors.white;
  Color get _onSurface => _isDark ? Colors.white : const Color(0xFF0F172A);

  final TextEditingController searchController = TextEditingController();

  String _search = '';
  String _filter = 'all';
  bool _busy = false;

  String _stringValue(Map<String, dynamic> data, List<String> keys) {
    for (final key in keys) {
      final value = data[key];
      if (value != null && value.toString().trim().isNotEmpty) {
        return value.toString().trim();
      }
    }
    return '';
  }

  String _userName(Map<String, dynamic> data) {
    return _stringValue(data, const [
      'name',
      'displayName',
      'fullName',
      'userName',
      'username',
    ]);
  }

  String _userPhone(Map<String, dynamic> data) {
    return _stringValue(data, const [
      'phone',
      'phoneNumber',
      'mobile',
    ]);
  }

  String _userEmail(Map<String, dynamic> data) {
    return _stringValue(data, const ['email']);
  }

  String _userImage(Map<String, dynamic> data) {
    return _stringValue(data, const [
      'photoUrl',
      'photoURL',
      'profileImageUrl',
      'profileImage',
      'imageUrl',
      'avatarUrl',
      'photo',
    ]);
  }

  String _normalizeArabicDigits(String value) {
    const arabic = '٠١٢٣٤٥٦٧٨٩';
    const persian = '۰۱۲۳۴۵۶۷۸۹';
    var result = value;
    for (var i = 0; i < 10; i++) {
      result = result.replaceAll(arabic[i], '$i');
      result = result.replaceAll(persian[i], '$i');
    }
    return result;
  }

  String _normalizePhone(String value) {
    var phone = _normalizeArabicDigits(value).replaceAll(
      RegExp(r'[\s\-\(\)]'),
      '',
    );

    if (phone.startsWith('+964')) {
      phone = phone.substring(4);
    } else if (phone.startsWith('00964')) {
      phone = phone.substring(5);
    } else if (phone.startsWith('964')) {
      phone = phone.substring(3);
    }

    if (phone.startsWith('0')) {
      phone = phone.substring(1);
    }

    return phone;
  }

  bool _matchesSearch(Map<String, dynamic> data) {
    final query = _search.trim().toLowerCase();
    if (query.isEmpty) return true;

    final name = _userName(data).toLowerCase();
    final email = _userEmail(data).toLowerCase();
    final phone = _normalizePhone(_userPhone(data));
    final normalizedQuery = _normalizeArabicDigits(query).toLowerCase();
    final queryPhone = _normalizePhone(normalizedQuery);

    return name.contains(normalizedQuery) ||
        email.contains(normalizedQuery) ||
        _userPhone(data).toLowerCase().contains(normalizedQuery) ||
        (queryPhone.isNotEmpty && phone.contains(queryPhone));
  }

  bool _matchesFilter(Map<String, dynamic> data) {
    final isAdmin = data['isAdmin'] == true;

    switch (_filter) {
      case 'admins':
        return isAdmin;
      case 'users':
        return !isAdmin;
      default:
        return true;
    }
  }

  Future<void> _setAdmin(
    DocumentSnapshot user,
    bool value,
  ) async {
    if (_busy) return;

    final data = user.data() as Map<String, dynamic>? ?? {};
    final targetIsAdmin = data['isAdmin'] == true;
    final targetIsSuperAdmin = data['isSuperAdmin'] == true;
    final denial = UsersManagementScreen.validateTargetAction(
      action: value ? 'set_admin' : 'revoke_admin',
      targetUid: user.id,
      targetIsAdmin: targetIsAdmin,
      targetIsSuperAdmin: targetIsSuperAdmin,
      actorIsSuperAdmin: _currentUserIsSuperAdmin,
      actorUid: _currentUid,
    );
    if (denial != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(denial),
        ),
      );
      return;
    }
    final name = _userName(data);
    final action = value
        ? 'تعيين هذا المستخدم كمدير؟'
        : 'سحب صلاحية المدير وإعادته إلى مستخدم عادي؟';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: _card,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            title: Text(
              value ? 'تعيين كمدير' : 'إزالة صلاحية المدير',
              style: TextStyle(
                color: _onSurface,
                fontWeight: FontWeight.w800,
              ),
            ),
            content: Text(
              '$action\n\n${name.isEmpty ? 'هذا المستخدم' : name}',
              style: TextStyle(
                color: Theme.of(dialogContext).colorScheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: value ? _gold : Colors.redAccent,
                  foregroundColor: value ? Colors.black : Colors.white,
                ),
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(value ? 'تعيين' : 'إزالة'),
              ),
            ],
          ),
        );
      },
    );

    if (confirmed != true) return;

    setState(() => _busy = true);

    try {
      await FirebaseFunctions.instance.httpsCallable('manageAdminRole').call({
        'targetUid': user.id,
        'action': value ? 'promote' : 'revoke',
      });
      _refreshTotals();
      _pageKey.currentState?.refresh();

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: value ? const Color(0xff166534) : _card,
          content: Text(
            value
                ? 'تم تعيين ${name.isEmpty ? 'المستخدم' : name} كمدير بنجاح'
                : 'تم سحب صلاحية المدير من ${name.isEmpty ? 'المستخدم' : name} وإعادته كمستخدم عادي',
          ),
        ),
      );
    } on FirebaseFunctionsException catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: Colors.red.shade900,
          content: Text(
            e.message ?? 'تعذر تحديث صلاحية المستخدم (${e.code})',
          ),
        ),
      );
    } on FirebaseException catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: Colors.red.shade900,
          content: Text(
            e.code == 'permission-denied'
                ? 'لا تملك صلاحية تنفيذ هذا الإجراء. تأكد من أن حساب الأدمن الحالي يحمل isAdmin = true في Firestore.'
                : 'تعذر تحديث صلاحية المستخدم: ${e.message ?? e.code}',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: Colors.red.shade900,
          content: Text('حدث خطأ أثناء تحديث صلاحية المدير: $e'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _deleteUser(DocumentSnapshot user) async {
    if (_busy) return;

    final data = user.data() as Map<String, dynamic>? ?? {};
    final denial = UsersManagementScreen.validateTargetAction(
      action: 'delete',
      targetUid: user.id,
      targetIsAdmin: data['isAdmin'] == true,
      actorUid: _currentUid,
    );
    if (denial != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(denial),
        ),
      );
      return;
    }
    final name = _userName(data);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: _card,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            title: Text(
              'حذف المستخدم',
              style: TextStyle(
                color: _onSurface,
                fontWeight: FontWeight.w800,
              ),
            ),
            content: Text(
              'هل أنت متأكد من حذف ${name.isEmpty ? 'هذا المستخدم' : name}؟\n\n'
              'سيتم حذف سجل المستخدم من Firestore',
              style: TextStyle(
                color: Theme.of(dialogContext).colorScheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.redAccent,
                ),
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('حذف'),
              ),
            ],
          ),
        );
      },
    );

    if (confirmed != true) return;

    setState(() => _busy = true);

    try {
      await FirebaseFunctions.instance
          .httpsCallable('deleteUserAccount')
          .call({'targetUid': user.id});
      _refreshTotals();

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('تم حذف المستخدم وفهارس الدخول المرتبطة بنجاح'),
        ),
      );
    } on FirebaseFunctionsException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: Colors.red.shade900,
          content: Text('تعذر حذف المستخدم: ${e.message ?? e.code}'),
        ),
      );
    } on FirebaseException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: Colors.red.shade900,
          content: Text('تعذر حذف المستخدم: ${e.message ?? e.code}'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Widget _buildAvatar(Map<String, dynamic> data) {
    final imageUrl = _userImage(data);
    final name = _userName(data);
    final firstLetter = name.isNotEmpty ? name.characters.first : 'م';

    return Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: _gold.withValues(alpha: .14),
        border: Border.all(
          color: _gold.withValues(alpha: .28),
          width: 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: imageUrl.isNotEmpty
          ? MediaImage(
              imageUrl,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => _fallbackAvatar(firstLetter),
            )
          : _fallbackAvatar(firstLetter),
    );
  }

  Widget _fallbackAvatar(String letter) {
    return Center(
      child: Text(
        letter,
        style: const TextStyle(
          color: _gold,
          fontSize: 22,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }

  Widget _buildFilterChip(String value, String label) {
    final selected = _filter == value;

    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) {
        setState(() => _filter = value);
      },
      selectedColor: _gold,
      backgroundColor: _card,
      side: BorderSide(
        color: selected ? _gold : _onSurface.withValues(alpha: .08),
      ),
      labelStyle: TextStyle(
        color: selected ? Colors.black : _onSurface.withValues(alpha: 0.70),
        fontWeight: FontWeight.w800,
        fontSize: 11,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: _bg,
        appBar: AppBar(
          backgroundColor: _bg,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          centerTitle: true,
          title: const Text(
            'إدارة المستخدمين',
            style: TextStyle(
              fontWeight: FontWeight.w900,
              fontSize: 18,
            ),
          ),
          actions: [
            IconButton(
                tooltip: 'تحديث',
                icon: const Icon(Icons.refresh),
                onPressed: () {
                  _pageKey.currentState?.refresh();
                  _refreshTotals();
                }),
            if (_busy)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Center(
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              ),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: SearchBarWidget(
                controller: searchController,
                hintText: 'ابحث بالاسم أو الهاتف أو البريد ',
                onChanged: (value) {
                  setState(() => _search = value.trim());
                },
              ),
            ),
            Expanded(
              child: _usersBuilder(
                (context, snapshot) {
                  if (snapshot.hasError) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          'تعذر تحميل المستخدمين\n${snapshot.error}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.redAccent,
                            height: 1.5,
                          ),
                        ),
                      ),
                    );
                  }

                  if (snapshot.connectionState == ConnectionState.waiting &&
                      !snapshot.hasData) {
                    return const Center(
                      child: CircularProgressIndicator(),
                    );
                  }

                  final allDocs = snapshot.data?.docs ?? const [];
                  final docs = allDocs.where((doc) {
                    final data = doc.data();
                    return _matchesSearch(data) && _matchesFilter(data);
                  }).toList();

                  return Column(
                    children: [
                      Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: _StatCard(
                          title: 'إجمالي المستخدمين',
                          value: _totals?.total.toString() ?? '—',
                          icon: Icons.people_alt_outlined,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _StatCard(
                          title: 'المديرون',
                          value: _totals?.admins.toString() ?? '—',
                          icon: Icons.admin_panel_settings_outlined,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 42,
                  child: ListView(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    scrollDirection: Axis.horizontal,
                    children: [
                      _buildFilterChip('all', 'الكل'),
                      const SizedBox(width: 8),
                      _buildFilterChip('users', 'المستخدمون'),
                      const SizedBox(width: 8),
                      _buildFilterChip('admins', 'المديرون'),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                Expanded(
                  child: docs.isEmpty
                      ? Center(
                          child: Text(
                            'لا توجد نتائج مطابقة',
                            style: TextStyle(
                              color: _onSurface.withValues(alpha: 0.60),
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                          itemCount: docs.length,
                          itemBuilder: (context, index) {
                            final user = docs[index];
                            final data = user.data();

                            final name = _userName(data);
                            final phone = _userPhone(data);
                            final email = _userEmail(data);
                            final isAdmin = data['isAdmin'] == true;

                            return Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              decoration: BoxDecoration(
                                color: _card,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                  color: isAdmin
                                      ? _gold.withValues(alpha: .24)
                                      : _onSurface.withValues(alpha: .06),
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: _isDark ? .12 : .05),
                                    blurRadius: 12,
                                    offset: const Offset(0, 5),
                                  ),
                                ],
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(11),
                                child: Row(
                                  children: [
                                    _buildAvatar(data),
                                    const SizedBox(width: 11),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  name.isEmpty
                                                      ? 'مستخدم بدون اسم'
                                                      : name,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    color: _onSurface,
                                                    fontSize: 14,
                                                    fontWeight: FontWeight.w900,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 7),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 7,
                                                  vertical: 3,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: isAdmin
                                                      ? _gold.withValues(
                                                          alpha: .14,
                                                        )
                                                      : _onSurface.withValues(
                                                          alpha: .06,
                                                        ),
                                                  borderRadius:
                                                      BorderRadius.circular(8),
                                                ),
                                                child: Text(
                                                  isAdmin ? 'مدير' : 'مستخدم',
                                                  style: TextStyle(
                                                    color: isAdmin
                                                        ? _gold
                                                        : _onSurface.withValues(alpha: 0.54),
                                                    fontSize: 9,
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          if (phone.isNotEmpty) ...[
                                            const SizedBox(height: 5),
                                            Text(
                                              phone,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: _onSurface.withValues(alpha: 0.70),
                                                fontSize: 11,
                                              ),
                                            ),
                                          ],
                                          if (email.isNotEmpty) ...[
                                            const SizedBox(height: 2),
                                            Text(
                                              email,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: _onSurface.withValues(alpha: 0.45),
                                                fontSize: 10,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 5),
                                    PopupMenuButton<String>(
                                      tooltip: 'إدارة المستخدم',
                                      color: _card,
                                      enabled: !_busy,
                                      icon: Icon(
                                        Icons.more_vert_rounded,
                                        color: _onSurface.withValues(alpha: 0.60),
                                      ),
                                      onSelected: (value) {
                                        if (value == 'admin') {
                                          _setAdmin(user, true);
                                        } else if (value == 'user') {
                                          _setAdmin(user, false);
                                        } else if (value == 'promote_rep') {
                                          _promoteToRepresentative(user);
                                        } else if (value == 'delete') {
                                          _deleteUser(user);
                                        }
                                      },
                                      itemBuilder: (context) {
                                        final isSelf =
                                            _currentUid != null &&
                                            user.id == _currentUid;
                                        final isTargetSuperAdmin =
                                            data['isSuperAdmin'] == true;
                                        final isProtectedRoot =
                                            isTargetSuperAdmin || isSelf;
                                        final canRevokeAdmin = isAdmin &&
                                            !isProtectedRoot &&
                                            _currentUserIsSuperAdmin;
                                        final isProtectedAdmin =
                                            isAdmin || isSelf;
                                        return [
                                          if (!isProtectedAdmin)
                                            const PopupMenuItem(
                                              value: 'promote_rep',
                                              child: Row(
                                                children: [
                                                  Icon(
                                                    Icons.badge_outlined,
                                                    color: _gold,
                                                    size: 19,
                                                  ),
                                                  SizedBox(width: 9),
                                                  Text('ترقية إلى مندوب'),
                                                ],
                                              ),
                                            ),
                                          if (!isProtectedAdmin &&
                                              _currentUserIsSuperAdmin)
                                            const PopupMenuItem(
                                              value: 'admin',
                                              child: Row(
                                                children: [
                                                  Icon(
                                                    Icons
                                                        .admin_panel_settings_outlined,
                                                    color: _gold,
                                                    size: 19,
                                                  ),
                                                  SizedBox(width: 9),
                                                  Text('تعيين كمدير'),
                                                ],
                                              ),
                                            ),
                                          if (canRevokeAdmin)
                                            const PopupMenuItem(
                                              value: 'user',
                                              child: Row(
                                                children: [
                                                  Icon(
                                                    Icons
                                                        .remove_moderator_outlined,
                                                    color: Colors.redAccent,
                                                    size: 19,
                                                  ),
                                                  SizedBox(width: 9),
                                                  Text('سحب صلاحية المدير'),
                                                ],
                                              ),
                                            ),
                                          if (isProtectedAdmin &&
                                              !canRevokeAdmin)
                                            PopupMenuItem(
                                              enabled: false,
                                              child: Row(
                                                children: [
                                                  const Icon(
                                                    Icons.shield_outlined,
                                                    color: _gold,
                                                    size: 19,
                                                  ),
                                                  const SizedBox(width: 9),
                                                  Text(isTargetSuperAdmin
                                                      ? 'حساب مدير رئيسي محمي'
                                                      : 'حساب إدارة محمي'),
                                                ],
                                              ),
                                            ),
                                          if (!isProtectedAdmin)
                                            const PopupMenuDivider(),
                                          if (!isProtectedAdmin)
                                            const PopupMenuItem(
                                              value: 'delete',
                                              child: Row(
                                                children: [
                                                  Icon(
                                                    Icons.delete_outline_rounded,
                                                    color: Colors.redAccent,
                                                    size: 19,
                                                  ),
                                                  SizedBox(width: 9),
                                                  Text('حذف المستخدم'),
                                                ],
                                              ),
                                            ),
                                        ];
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            );
          },
        ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }
}

class _StatCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;

  const _StatCard({
    required this.title,
    required this.value,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final onSurface = isDark ? Colors.white : const Color(0xFF0F172A);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xff1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: const Color(0xffC5A16B).withValues(alpha: .10),
        ),
      ),
      child: Row(
        children: [
          const SizedBox(width: 2),
          Icon(
            icon,
            color: const Color(0xffC5A16B),
            size: 20,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: onSurface.withValues(alpha: 0.54),
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: TextStyle(
                    color: onSurface,
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
