import '../../bookings/booking_widgets.dart';
import '../../bookings/booking_experience.dart';
import '../../bookings/booking_decision_ui.dart';
import 'package:flutter/material.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

String _normalizeDigitsAndTrim(String raw) {
  final buffer = StringBuffer();
  for (final codeUnit in raw.codeUnits) {
    if (codeUnit >= 0x0660 && codeUnit <= 0x0669) {
      buffer.writeCharCode(0x30 + (codeUnit - 0x0660));
    } else if (codeUnit >= 0x06F0 && codeUnit <= 0x06F9) {
      buffer.writeCharCode(0x30 + (codeUnit - 0x06F0));
    } else {
      buffer.writeCharCode(codeUnit);
    }
  }
  return buffer.toString().replaceAll(RegExp(r'\s+'), '').trim();
}

String? _validatePaymentMethodNumber(
  String method,
  String number, {
  required bool enabled,
}) {
  if (enabled && number.isEmpty) {
    switch (method) {
      case 'qicard':
        return 'يرجى إدخال رقم بطاقة كي قبل تفعيل الوسيلة.';
      case 'zaincash':
        return 'يرجى إدخال رقم زين كاش قبل تفعيل الوسيلة.';
      case 'manual':
        return 'يرجى إدخال رقم هاتف التسليم اليدوي قبل التفعيل.';
      default:
        return 'يرجى إدخال رقم حساب صالح قبل التفعيل.';
    }
  }
  if (number.isEmpty) return null;
  if (method == 'qicard' && !RegExp(r'^[0-9]{10,16}$').hasMatch(number)) {
    return 'رقم كي غير صالح — يجب أن يتكون من 10 إلى 16 رقماً إنجليزياً.';
  }
  if (method == 'zaincash' && !RegExp(r'^07[0-9]{9}$').hasMatch(number)) {
    return 'رقم زين كاش غير صالح — يجب أن يكون 11 رقماً ويبدأ بـ 07.';
  }
  if (method == 'manual' &&
      !RegExp(r'^(?:\+?964|0)7[0-9]{9}$').hasMatch(number)) {
    return 'رقم هاتف التسليم اليدوي غير صالح — أدخل 11 رقماً يبدأ بـ 07 أو +9647.';
  }
  return null;
}

Future<Map<String, dynamic>> paymentSettingsCall(
    String name, Map<String, dynamic> data) async {
  Future<Map<String, dynamic>> invoke() async {
    final result =
        await FirebaseFunctions.instance.httpsCallable(name).call(data);
    return Map<String, dynamic>.from(result.data as Map);
  }

  // Refresh ID token before reading settings so newly granted custom claims
  // (canManagePaymentAccounts) take effect immediately without re-login.
  if (name == 'getPaymentAccountSettings' && Firebase.apps.isNotEmpty) {
    try {
      await FirebaseAuth.instance.currentUser?.getIdToken(true);
    } catch (_) {}
  }

  try {
    return await invoke();
  } on FirebaseFunctionsException catch (e) {
    if (e.code == 'permission-denied' && Firebase.apps.isNotEmpty) {
      try {
        await FirebaseAuth.instance.currentUser?.getIdToken(true);
        return await invoke();
      } catch (_) {
        rethrow;
      }
    }
    rethrow;
  }
}

class PaymentAccountSettingsScreen extends StatefulWidget {
  const PaymentAccountSettingsScreen(
      {super.key, this.call = paymentSettingsCall});
  final Future<Map<String, dynamic>> Function(String, Map<String, dynamic>)
      call;
  @override
  State<PaymentAccountSettingsScreen> createState() =>
      _PaymentAccountSettingsScreenState();
}

class _PaymentAccountSettingsScreenState
    extends State<PaymentAccountSettingsScreen> {
  static const _methods = ['qicard', 'zaincash', 'manual'];

  final controllers = {
    for (final m in _methods) m: TextEditingController()
  };
  final enabled = {for (final m in _methods) m: false};
  final savedNumbers = {for (final m in _methods) m: ''};
  final savedEnabled = {for (final m in _methods) m: false};
  int revision = 0;
  bool loaded = false, busy = false, refreshing = false;
  String? error;
  String? successMessage;
  @override
  void initState() {
    super.initState();
    load();
  }

  void _applyServerState(Map<String, dynamic> result) {
    final methodsMap = result['methods'] as Map? ?? {};
    for (final m in _methods) {
      final item = methodsMap[m] as Map? ?? const {};
      final number = (item['number'] ?? '').toString();
      final isOn = item['enabled'] == true;
      controllers[m]!.text = number;
      enabled[m] = isOn;
      savedNumbers[m] = number;
      savedEnabled[m] = isOn;
    }
    revision = result['revision'] is num ? (result['revision'] as num).toInt() : 0;
    loaded = true;
  }

  String _friendlyLoadError(Object e) {
    if (e is FirebaseFunctionsException) {
      switch (e.code) {
        case 'unauthenticated':
          return 'انتهت جلسة الدخول؛ يرجى تسجيل الدخول بحساب مدير مخوّل.';
        case 'permission-denied':
          return 'تعذر تحميل الحسابات؛ يلزم مدير مخوّل.';
        case 'unavailable':
        case 'deadline-exceeded':
          return 'تعذر الاتصال بالخادم؛ تحقق من اتصال الإنترنت ثم أعد المحاولة.';
        default:
          return e.message?.trim().isNotEmpty == true
              ? e.message!.trim()
              : 'تعذر تحميل الحسابات؛ يلزم مدير مخوّل.';
      }
    }
    return 'تعذر تحميل الحسابات؛ يلزم مدير مخوّل.';
  }

  Future<void> load({bool clearMessages = false}) async {
    if (mounted) {
      setState(() {
        refreshing = true;
        if (clearMessages) {
          error = null;
          successMessage = null;
        }
      });
    }
    try {
      final result = await widget.call('getPaymentAccountSettings', {});
      if (!mounted) return;
      setState(() {
        _applyServerState(result);
        error = null;
        refreshing = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          error = _friendlyLoadError(e);
          refreshing = false;
        });
      }
    }
  }

  Future<void> save({String? successNote}) async {
    if (!loaded || busy) return;
    final payload = <String, Map<String, dynamic>>{};
    for (final m in _methods) {
      final normalized = _normalizeDigitsAndTrim(controllers[m]!.text);
      controllers[m]!.text = normalized;
      final isOn = enabled[m] ?? false;
      final validationError =
          _validatePaymentMethodNumber(m, normalized, enabled: isOn);
      if (validationError != null) {
        setState(() {
          error = validationError;
          successMessage = null;
        });
        return;
      }
      payload[m] = {
        'number': normalized,
        'enabled': isOn,
      };
    }

    setState(() {
      busy = true;
      error = null;
      successMessage = null;
    });
    try {
      await widget.call('savePaymentAccountSettings', {
        'revision': revision,
        'methods': payload,
      });
      if (!mounted) return;
      try {
        final refreshed = await widget.call('getPaymentAccountSettings', {});
        if (mounted) _applyServerState(refreshed);
      } catch (_) {
        revision++;
        for (final m in _methods) {
          savedNumbers[m] = payload[m]!['number'] as String;
          savedEnabled[m] = payload[m]!['enabled'] as bool;
        }
      }
      if (!mounted) return;
      final msg = successNote ?? 'تم حفظ حسابات الدفع';
      setState(() {
        successMessage = msg;
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    } on FirebaseFunctionsException catch (e) {
      if (mounted) {
        String msg;
        if (e.code == 'aborted') {
          msg = 'تم تحديث الإعدادات من جلسة أخرى؛ جارٍ إعادة التحميل...';
          load();
        } else if (e.code == 'permission-denied') {
          msg = 'ليست لديك صلاحية حفظ حسابات الدفع؛ يلزم مدير مخوّل.';
        } else if (e.code == 'unavailable' || e.code == 'deadline-exceeded') {
          msg = 'تعذر الاتصال بالخادم أثناء الحفظ؛ تحقق من الإنترنت وأعد المحاولة.';
        } else {
          msg = e.message?.trim().isNotEmpty == true
              ? e.message!.trim()
              : 'تعذر الحفظ';
        }
        setState(() => error = msg);
      }
    } catch (_) {
      if (mounted) setState(() => error = 'تعذر الحفظ');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _clearAndDisableMethod(String method) async {
    if (!loaded || busy) return;
    setState(() {
      controllers[method]!.clear();
      enabled[method] = false;
    });
    await save(successNote: 'تم مسح الرقم وتعطيل ${_titleFor(method)} وحفظ التغيير');
  }

  String _titleFor(String method) {
    switch (method) {
      case 'qicard':
        return 'كي (Ki / Qi)';
      case 'zaincash':
        return 'زين كاش (Zain Cash)';
      case 'manual':
        return 'التسليم اليدوي (لاشتراكات المكاتب فقط)';
      default:
        return method;
    }
  }

  String _subtitleFor(String method) {
    switch (method) {
      case 'qicard':
        return 'رقم مكون من 10–16 رقمًا.';
      case 'zaincash':
        return 'رقم من 11 رقمًا يبدأ بـ07.';
      case 'manual':
        return 'رقم هاتف للتنسيق عند اختيار التسليم اليدوي (11 رقمًا يبدأ بـ07 أو +9647).';
      default:
        return '';
    }
  }

  String _fieldLabelFor(String method) =>
      method == 'manual' ? 'رقم هاتف التسليم اليدوي' : 'رقم حساب المستلم';

  String _saveLabelFor(String method) {
    switch (method) {
      case 'qicard':
        return 'حفظ حساب كي';
      case 'zaincash':
        return 'حفظ حساب زين كاش';
      case 'manual':
        return 'حفظ التسليم اليدوي';
      default:
        return 'حفظ';
    }
  }

  @override
  void dispose() {
    for (final c in controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => BookingScaffold(
      appBar: AppBar(
        title: const Text('حسابات الدفع المشتركة'),
        actions: [
          IconButton(
            tooltip: 'تحديث من الخادم',
            onPressed: busy || refreshing
                ? null
                : () => load(clearMessages: true),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
        const BookingSection(
            title: 'المستلم المعتمد وطرق الدفع',
            subtitle:
                'حسابات كي وزين كاش مشتركة بين الاشتراكات والحجوزات، بينما التسليم اليدوي مخصص لاشتراكات المكاتب فقط. يتطلب التعديل صلاحية الخادم.',
            child: Text(
                'لا تتضمن الإعدادات الحالية اسم صاحب الحساب. لا يعرض التطبيق اسم مستلم مفترض.',
                style: TextStyle(height: 1.8))),
        if ((!loaded && error == null) || refreshing)
          const LinearProgressIndicator(),
        if (error != null) BookingActionReason(reason: error!),
        if (successMessage != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              successMessage!,
              style: const TextStyle(
                color: Colors.green,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        if (error != null && !loaded)
          OutlinedButton(
              onPressed: busy
                  ? null
                  : () {
                      setState(() => error = null);
                      load();
                    },
              child: const Text('إعادة تحميل الحسابات')),
        for (final method in _methods)
          BookingSection(
              title: _titleFor(method),
              subtitle: _subtitleFor(method),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'الحالة الحالية: ${savedEnabled[method]! ? 'مفعّل' : 'معطّل'}'
                      ' • الرقم المحفوظ: ${savedNumbers[method]!.isEmpty ? 'غير محدد' : savedNumbers[method]!}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 10),
                    TextField(
                        controller: controllers[method],
                        enabled: loaded && !busy,
                        keyboardType: TextInputType.phone,
                        textDirection: TextDirection.ltr,
                        decoration: InputDecoration(
                            labelText: _fieldLabelFor(method),
                            prefixIcon: Icon(method == 'manual'
                                ? Icons.phone_outlined
                                : Icons.account_balance_wallet_outlined))),
                    SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('إتاحة الوسيلة للمستخدمين'),
                        value: enabled[method]!,
                        onChanged: loaded && !busy
                            ? (value) =>
                                setState(() => enabled[method] = value)
                            : null),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: loaded && !busy ? save : null,
                        icon: const Icon(Icons.save_outlined),
                        label: Text(busy ? 'جارٍ الحفظ' : _saveLabelFor(method)),
                      ),
                    ),
                    if (savedNumbers[method]!.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: TextButton.icon(
                          style: TextButton.styleFrom(
                            foregroundColor: const Color(0xFFDC2626),
                          ),
                          onPressed: loaded && !busy
                              ? () => _clearAndDisableMethod(method)
                              : null,
                          icon: const Icon(Icons.delete_outline, size: 18),
                          label: const Text('مسح الرقم وتعطيل الوسيلة'),
                        ),
                      ),
                    ],
                  ])),
        if (!loaded)
          const BookingActionReason(
              reason:
                  'الحفظ معطل حتى تحميل الأرقام والإصدار المعتمد من الخادم.')
        else if (busy)
          const BookingActionReason(
              reason: 'الحفظ معطل أثناء تنفيذ الطلب السابق.'),
        FilledButton.icon(
            onPressed: loaded && !busy ? save : null,
            icon: const Icon(Icons.save_outlined),
            label: Text(busy ? 'جارٍ الحفظ' : 'حفظ حسابات الدفع')),
        const BookingActionReason(
            reason:
                'إيقاف وسيلة يخفيها من خيارات الدفع. لا يحذف ذلك بيانات التحويل المحفوظة مع الحجوزات أو الاشتراكات السابقة.'),
      ])));
}
