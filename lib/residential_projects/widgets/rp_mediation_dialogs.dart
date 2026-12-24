import 'package:flutter/material.dart';
import '../models/rp_models.dart';
import '../services/rp_service.dart';

/// Dual-channel mediation message composer & history viewer wired to
/// `rpSendMediationMessage` and `fetchMediationMessages`.
/// Enforces client-side anti-contact-leakage hint in addition to server-side guard.
class RpMediationMessageDialog extends StatefulWidget {
  const RpMediationMessageDialog({
    super.key,
    required this.requestId,
    required this.defaultChannel,
    this.allowChannelSwitch = false,
    this.allowInternalNote = false,
    this.service,
    this.onlyApprovedNonInternal = false,
  });

  final String requestId;
  final String defaultChannel; // 'customer' | 'owner'
  final bool allowChannelSwitch;
  final bool allowInternalNote;
  final RpService? service;
  final bool onlyApprovedNonInternal;

  @override
  State<RpMediationMessageDialog> createState() =>
      _RpMediationMessageDialogState();
}

class _RpMediationMessageDialogState extends State<RpMediationMessageDialog> {
  final TextEditingController _textCtrl = TextEditingController();
  late String _channel = widget.defaultChannel;
  bool _isInternalNote = false;
  bool _loadingHistory = false;
  bool _loadingOlder = false;
  bool _sending = false;
  bool _hasMore = false;
  String? _error;
  String? _historyError;
  String? _successMessage;
  List<RpMediationMessage> _messages = [];

  @override
  void initState() {
    super.initState();
    if (widget.service != null) {
      _loadMessages();
    }
  }

  @override
  void didUpdateWidget(covariant RpMediationMessageDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.service != null &&
        (widget.requestId != oldWidget.requestId ||
            widget.service != oldWidget.service)) {
      _loadMessages();
    }
  }

  @override
  void dispose() {
    _textCtrl.dispose();
    super.dispose();
  }

  String _roleLabel(String role) {
    switch (role) {
      case 'admin':
        return 'الإدارة';
      case 'manager':
        return 'المشرف';
      case 'owner':
        return 'المالك';
      case 'customer':
        return 'العميل';
      default:
        return 'المنصة';
    }
  }

  String _formatTime(int? ms) {
    if (ms == null || ms <= 0) return 'الآن';
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} $h:$m';
  }

  Future<void> _loadMessages() async {
    final svc = widget.service;
    if (svc == null) return;
    setState(() {
      _loadingHistory = true;
      _historyError = null;
    });
    try {
      final list = await svc.fetchMediationMessages(
        requestId: widget.requestId,
        channel: _channel,
        onlyApprovedNonInternal: widget.onlyApprovedNonInternal,
        limit: 30,
      );
      if (!mounted) return;
      setState(() {
        _messages = list;
        _hasMore = list.length >= 30;
        _loadingHistory = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingHistory = false;
        _historyError = 'تعذر تحميل سجل المحادثة: $e';
      });
    }
  }

  Future<void> _loadOlderMessages() async {
    final svc = widget.service;
    if (svc == null || _messages.isEmpty || _loadingOlder) return;
    final oldestMs = _messages.first.createdAtMs;
    if (oldestMs == null) return;
    setState(() => _loadingOlder = true);
    try {
      final older = await svc.fetchMediationMessages(
        requestId: widget.requestId,
        channel: _channel,
        onlyApprovedNonInternal: widget.onlyApprovedNonInternal,
        limit: 30,
        beforeCreatedAtMs: oldestMs,
      );
      if (!mounted) return;
      setState(() {
        _messages = [...older, ..._messages];
        _hasMore = older.length >= 30;
        _loadingOlder = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingOlder = false);
    }
  }

  Future<void> _handleSend() async {
    if (_sending) return;
    final text = _textCtrl.text.trim();
    if (text.isEmpty) {
      setState(() => _error = 'يرجى كتابة نص الرسالة أولاً.');
      return;
    }
    if (!_isInternalNote && RpContactGuard.containsContactLeakage(text)) {
      setState(() => _error =
          'يُمنع مشاركة أرقام الهواتف أو البريد أو الروابط المباشرة.');
      return;
    }
    final svc = widget.service;
    if (svc == null) {
      Navigator.pop<Map<String, dynamic>>(context, {
        'requestId': widget.requestId,
        'channel': _channel,
        'text': text,
        'isInternalNote': _isInternalNote,
      });
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
      _successMessage = null;
    });
    try {
      await svc.sendMediationMessage(
        requestId: widget.requestId,
        channel: _channel,
        text: text,
        isInternalNote: _isInternalNote,
      );
      if (!mounted) return;
      _textCtrl.clear();
      setState(() {
        _sending = false;
        _successMessage = 'تم إرسال الرسالة بنجاح';
      });
      await _loadMessages();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = 'تعذر إرسال الرسالة (تم حفظ النص للمحاولة مجدداً): $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final iconColor = RpPalette.iconColor(context);
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: const Text('مركز وساطة الرسائل'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.allowChannelSwitch)
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: _channel,
                    decoration: const InputDecoration(labelText: 'القناة'),
                    items: const [
                      DropdownMenuItem(
                        value: 'customer',
                        child: Text('قناة العميل (معزولة)'),
                      ),
                      DropdownMenuItem(
                        value: 'owner',
                        child: Text('قناة المالك (معزولة)'),
                      ),
                    ],
                    onChanged: _sending
                        ? null
                        : (v) {
                            if (v != null) {
                              setState(() => _channel = v);
                              if (widget.service != null) _loadMessages();
                            }
                          },
                  ),
                if (widget.service != null) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Icon(Icons.history_outlined,
                          size: RpPalette.iconSize, color: iconColor),
                      const SizedBox(width: 6),
                      const Expanded(
                        child: Text(
                          'سجل المحادثة',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                      IconButton(
                        tooltip: 'تحديث السجل',
                        icon: Icon(Icons.refresh_outlined,
                            size: RpPalette.iconSize, color: iconColor),
                        onPressed: _loadingHistory ? null : _loadMessages,
                      ),
                    ],
                  ),
                  Container(
                    constraints: const BoxConstraints(maxHeight: 220),
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: Colors.grey.withValues(alpha: 0.3),
                      ),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: _loadingHistory
                        ? const Center(
                            child: Padding(
                              padding: EdgeInsets.all(16),
                              child: CircularProgressIndicator(),
                            ),
                          )
                        : _historyError != null
                            ? Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      _historyError!,
                                      style: const TextStyle(
                                        color: Colors.redAccent,
                                        fontSize: 12,
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: _loadMessages,
                                      child: const Text('إعادة المحاولة'),
                                    ),
                                  ],
                                ),
                              )
                            : _messages.isEmpty
                                ? const Center(
                                    child: Padding(
                                      padding: EdgeInsets.all(16),
                                      child: Text(
                                        'لا توجد رسائل سابقة في هذه القناة.',
                                        style: TextStyle(fontSize: 12),
                                      ),
                                    ),
                                  )
                                : ListView(
                                    shrinkWrap: true,
                                    padding: const EdgeInsets.all(8),
                                    children: [
                                      if (_hasMore)
                                        TextButton(
                                          onPressed: _loadingOlder
                                              ? null
                                              : _loadOlderMessages,
                                          child: Text(_loadingOlder
                                              ? 'جاري التحميل...'
                                              : 'تحميل رسائل أقدم'),
                                        ),
                                      for (final m in _messages)
                                        Padding(
                                          padding:
                                              const EdgeInsets.only(bottom: 6),
                                          child: Container(
                                            padding: const EdgeInsets.all(8),
                                            decoration: BoxDecoration(
                                              color: m.isInternalNote
                                                  ? Colors.amber
                                                      .withValues(alpha: 0.14)
                                                  : Colors.grey
                                                      .withValues(alpha: 0.1),
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Row(
                                                  children: [
                                                    Text(
                                                      _roleLabel(m.senderRole) +
                                                          (m.isInternalNote
                                                              ? ' · ملاحظة داخلية'
                                                              : ''),
                                                      style: const TextStyle(
                                                        fontSize: 11,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                      ),
                                                    ),
                                                    const Spacer(),
                                                    Text(
                                                      _formatTime(m.createdAtMs),
                                                      style: TextStyle(
                                                        fontSize: 10,
                                                        color: iconColor,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                                const SizedBox(height: 4),
                                                Text(
                                                  m.text,
                                                  style: const TextStyle(
                                                      fontSize: 13),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                  ),
                ],
                const SizedBox(height: 8),
                TextField(
                  controller: _textCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'نص الرسالة *',
                    hintText: 'لا يُسمح بمشاركة أرقام هواتف أو روابط تواصل مباشرة',
                  ),
                ),
                if (widget.allowInternalNote) ...[
                  const SizedBox(height: 6),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('ملاحظة داخلية للإدارة والمشرف فقط'),
                    value: _isInternalNote,
                    onChanged: (v) => setState(() => _isInternalNote = v),
                  ),
                ],
                if (_successMessage != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    _successMessage!,
                    style: const TextStyle(color: Colors.green, fontSize: 12),
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _error!,
                    style: const TextStyle(color: Colors.redAccent, fontSize: 12),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _sending ? null : () => Navigator.pop(context),
            child: const Text('إغلاق'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: RpPalette.gold,
              foregroundColor: RpPalette.navy,
            ),
            onPressed: _sending ? null : _handleSend,
            child: Text(_sending ? 'جاري الإرسال...' : 'إرسال'),
          ),
        ],
      ),
    );
  }
}

/// Offer creation dialog wired to `rpManageOffer(action: 'create')`.
class RpCreateOfferDialog extends StatefulWidget {
  const RpCreateOfferDialog({
    super.key,
    required this.requestId,
  });

  final String requestId;

  @override
  State<RpCreateOfferDialog> createState() => _RpCreateOfferDialogState();
}

class _RpCreateOfferDialogState extends State<RpCreateOfferDialog> {
  final TextEditingController _priceCtrl = TextEditingController();
  final TextEditingController _planCtrl = TextEditingController();
  final TextEditingController _termsCtrl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _priceCtrl.dispose();
    _planCtrl.dispose();
    _termsCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: const Text('إنشاء عرض سعر'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: _priceCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'سعر العرض (د.ع) *'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _planCtrl,
                  decoration: const InputDecoration(labelText: 'خطة الدفع (اختياري)'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _termsCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'الشروط والملاحظات (اختياري)'),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _error!,
                    style: const TextStyle(color: Colors.redAccent, fontSize: 12),
                  ),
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
              final price = double.tryParse(_priceCtrl.text.trim());
              if (price == null || price <= 0) {
                setState(() => _error = 'يرجى إدخال سعر عرض صحيح أكبر من صفر.');
                return;
              }
              final combined = '${_planCtrl.text} ${_termsCtrl.text}';
              if (RpContactGuard.containsContactLeakage(combined)) {
                setState(() =>
                    _error = 'لا يجوز تضمين بيانات تواصل داخل عرض السعر.');
                return;
              }
              Navigator.pop<Map<String, dynamic>>(context, {
                'action': 'create',
                'requestId': widget.requestId,
                'offeredPrice': price,
                'paymentPlan': _planCtrl.text.trim(),
                'terms': _termsCtrl.text.trim(),
              });
            },
            child: const Text('حفظ العرض'),
          ),
        ],
      ),
    );
  }
}

/// Offer response dialog wired to `rpManageOffer(action: 'respond')`.
class RpRespondOfferDialog extends StatefulWidget {
  const RpRespondOfferDialog({
    super.key,
    required this.requestId,
    required this.offerId,
  });

  final String requestId;
  final String offerId;

  @override
  State<RpRespondOfferDialog> createState() => _RpRespondOfferDialogState();
}

class _RpRespondOfferDialogState extends State<RpRespondOfferDialog> {
  final TextEditingController _noteCtrl = TextEditingController();
  String _decision = 'accepted';
  String? _error;

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: const Text('الرد على عرض السعر'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _decision,
              decoration: const InputDecoration(labelText: 'القرار'),
              items: const [
                DropdownMenuItem(value: 'accepted', child: Text('قبول العرض')),
                DropdownMenuItem(value: 'countered', child: Text('عرض مضاد / تفاوض')),
                DropdownMenuItem(value: 'rejected', child: Text('رفض العرض')),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _decision = v);
              },
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _noteCtrl,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'ملاحظة الرد (اختياري)'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!,
                  style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
            ],
          ],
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
              final note = _noteCtrl.text.trim();
              if (RpContactGuard.containsContactLeakage(note)) {
                setState(() =>
                    _error = 'لا يجوز تضمين بيانات تواصل داخل الرد على العرض.');
                return;
              }
              Navigator.pop<Map<String, dynamic>>(context, {
                'action': 'respond',
                'requestId': widget.requestId,
                'offerId': widget.offerId,
                'decision': _decision,
                'responseNote': note,
              });
            },
            child: const Text('تأكيد الرد'),
          ),
        ],
      ),
    );
  }
}
