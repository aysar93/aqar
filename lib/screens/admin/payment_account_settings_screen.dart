import '../../bookings/booking_widgets.dart';
import '../../bookings/booking_experience.dart';
import '../../bookings/booking_decision_ui.dart';
import 'package:flutter/material.dart';
import 'package:cloud_functions/cloud_functions.dart';

Future<Map<String, dynamic>> paymentSettingsCall(
    String name, Map<String, dynamic> data) async {
  final result =
      await FirebaseFunctions.instance.httpsCallable(name).call(data);
  return Map<String, dynamic>.from(result.data as Map);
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
  bool loaded = false, busy = false;
  String? error;
  String? successMessage;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final result = await widget.call('getPaymentAccountSettings', {});
      if (!mounted) return;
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
      setState(() {
        revision = result['revision'] as int? ?? 0;
        loaded = true;
      });
    } catch (e) {
      if (mounted) {
        setState(() => error = 'تعذر تحميل الحسابات؛ يلزم مدير مخوّل.');
      }
    }
  }

  Future<void> save() async {
    if (!loaded || busy) return;
    setState(() {
      busy = true;
      error = null;
      successMessage = null;
    });
    try {
      final payload = {
        for (final m in _methods)
          m: {
            'number': m == 'manual'
                ? controllers[m]!.text.replaceAll(RegExp(r'\s+'), '').trim()
                : controllers[m]!.text.trim(),
            'enabled': enabled[m]
          }
      };
      await widget.call('savePaymentAccountSettings', {
        'revision': revision,
        'methods': payload,
      });
      if (!mounted) return;
      revision++;
      for (final m in _methods) {
        savedNumbers[m] = payload[m]!['number'] as String;
        savedEnabled[m] = payload[m]!['enabled'] as bool;
      }
      setState(() {
        successMessage = 'تم حفظ حسابات الدفع';
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('تم حفظ حسابات الدفع')));
    } on FirebaseFunctionsException catch (e) {
      if (mounted) setState(() => error = e.message ?? 'تعذر الحفظ');
    } catch (_) {
      if (mounted) setState(() => error = 'تعذر الحفظ');
    } finally {
      if (mounted) setState(() => busy = false);
    }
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
      appBar: AppBar(title: const Text('حسابات الدفع المشتركة')),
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
        if (!loaded && error == null) const LinearProgressIndicator(),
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
