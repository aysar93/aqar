import 'package:cloud_firestore/cloud_firestore.dart';

class SubscriptionPaymentAccounts {
  static Map<String, dynamic> parse(
    Map<String, dynamic>? data, {
    bool includeManual = false,
  }) {
    final methods = data?['methods'] as Map? ?? {};
    final allowed = includeManual
        ? const ['qicard', 'zaincash', 'manual']
        : const ['qicard', 'zaincash'];
    return Map<String, dynamic>.fromEntries(methods.entries.where((e) {
      final c = e.value as Map;
      final number = c['number'];
      return allowed.contains(e.key) &&
          c['enabled'] == true &&
          number is String &&
          (e.key == 'qicard'
                  ? RegExp(r'^[0-9]{10,16}$')
                  : e.key == 'zaincash'
                      ? RegExp(r'^07[0-9]{9}$')
                      : RegExp(r'^(?:\+?964|0)7[0-9]{9}$'))
              .hasMatch(number);
    }).map((e) =>
        MapEntry(e.key as String, Map<String, dynamic>.from(e.value as Map))));
  }

  static Stream<Map<String, dynamic>> watch({bool includeManual = false}) =>
      FirebaseFirestore.instance
          .doc('payment_accounts/shared')
          .snapshots()
          .map((s) => parse(s.data(), includeManual: includeManual));

  static Future<Map<String, dynamic>> load({bool includeManual = false}) async =>
      parse(
        (await FirebaseFirestore.instance
                .doc('payment_accounts/shared')
                .get(const GetOptions(source: Source.server)))
            .data(),
        includeManual: includeManual,
      );
}
