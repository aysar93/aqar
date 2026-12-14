import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_core/firebase_core.dart';

/// Machine-readable reason attached by `actOnBooking` / `getBookingFinancePreview`
/// in `HttpsError.details.reason` (see functions/booking_functions.js).
String? bookingActionErrorReason(Object error) {
  if (error is FirebaseFunctionsException) {
    final details = error.details;
    if (details is Map && details['reason'] is String) {
      return details['reason'] as String;
    }
  }
  return null;
}

const Map<String, String> _reasonMessages = {
  'admin_or_finance_required':
      'هذا الإجراء متاح لحساب الإدارة أو المراجع المالي المعتمد فقط.',
  'reviewer_is_owner':
      'لا يمكن لصاحب المكان اعتماد عربون أو تسوية حجزه بنفسه.',
  'reviewer_is_customer':
      'لا يمكن للزبون اعتماد عربون أو تسوية حجزه بنفسه.',
  'reviewer_is_venue_staff':
      'لا يمكن لموظف لدى صاحب المكان اعتماد أو تسوية حجز يعمل فيه بنفسه.',
  'already_reviewed':
      'تمت مراجعة عربون هذا الحجز مسبقاً؛ حدّث الصفحة لعرض حالته الحالية.',
  'not_awaiting_payment_review':
      'الحجز ليس بانتظار مراجعة العربون حالياً؛ يجب أن يرفع الزبون إيصال الدفع أولاً.',
};

/// User-facing Arabic message for a failed booking action. Never exposes
/// exception class names, plugin prefixes or stack traces.
String bookingActionErrorMessage(Object error) {
  final reason = bookingActionErrorReason(error);
  if (reason != null && _reasonMessages.containsKey(reason)) {
    return _reasonMessages[reason]!;
  }
  if (error is TimeoutException) {
    return 'انتهت مهلة الاتصال؛ تحقق من الإنترنت وأعد المحاولة';
  }
  if (error is FirebaseException) {
    final message = error.message?.trim();
    if (message != null && message.isNotEmpty) return message;
    return 'تعذر تنفيذ العملية، حاول مرة أخرى';
  }
  if (error is StateError) return error.message;
  return 'تعذر تنفيذ العملية، حاول مرة أخرى';
}
