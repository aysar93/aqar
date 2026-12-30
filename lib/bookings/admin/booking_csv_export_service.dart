import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

class BookingCsvExportService {
  static const String utf8Bom = '\uFEFF';

  static String _escape(dynamic val) {
    if (val == null) return '""';
    final s = val.toString().replaceAll('"', '""');
    return '"$s"';
  }

  static String _formatDate(dynamic dateVal) {
    if (dateVal == null) return '';
    try {
      DateTime dt;
      if (dateVal is DateTime) {
        dt = dateVal;
      } else if (dateVal is num) {
        dt = DateTime.fromMillisecondsSinceEpoch(dateVal.toInt());
      } else if (dateVal is String) {
        dt = DateTime.tryParse(dateVal) ?? DateTime.now();
      } else {
        final dynamic ts = dateVal;
        if (ts.toDate != null && ts.toDate is Function) {
          dt = ts.toDate() as DateTime;
        } else {
          return dateVal.toString();
        }
      }
      return DateFormat('yyyy/MM/dd HH:mm').format(dt);
    } catch (_) {
      return dateVal.toString();
    }
  }

  static String _translateCategory(dynamic cat) {
    switch (cat?.toString().toLowerCase()) {
      case 'chalet':
        return 'شاليه';
      case 'farm':
        return 'مزرعة';
      case 'hall':
        return 'قاعة';
      default:
        return cat?.toString() ?? 'غير محدد';
    }
  }

  static String _translateStatus(dynamic status) {
    switch (status?.toString().toLowerCase()) {
      case 'requested':
        return 'طلب جديد';
      case 'held':
        return 'بانتظار التحويل';
      case 'payment_review':
        return 'قيد المراجعة المالية';
      case 'payment_rejected':
        return 'إيصال مرفوض';
      case 'confirmed':
        return 'مؤكد';
      case 'arrived':
        return 'قيد الإشغال (تم الدخول)';
      case 'completed':
        return 'مكتمل';
      case 'cancelled':
        return 'ملغي';
      case 'rejected':
        return 'مرفوض';
      case 'expired':
        return 'منتهي الصلاحية';
      case 'cancel_requested':
        return 'طلب إلغاء';
      default:
        return status?.toString() ?? 'غير معروف';
    }
  }

  static String _translateLedgerType(dynamic action) {
    switch (action?.toString().toLowerCase()) {
      case 'confirm_payment':
      case 'confirmPayment':
      case 'deposit_confirmed':
        return 'تأكيد عربون';
      case 'reject_payment':
      case 'rejectPayment':
      case 'deposit_rejected':
        return 'رفض إيصال';
      case 'settle_refund':
      case 'settleRefund':
      case 'refund':
        return 'استرداد زبون';
      case 'settle_owner':
      case 'settleOwner':
      case 'owner_payout':
        return 'تسوية مالك';
      case 'commission':
        return 'عمولة المنصة';
      default:
        return action?.toString() ?? 'قيد مالي';
    }
  }

  /// Exports bookings list to CSV format with UTF-8 BOM
  static String generateBookingsCsv(List<Map<String, dynamic>> bookings) {
    final headers = [
      'رقم الحجز',
      'تاريخ الإنشاء',
      'المكان',
      'النوع',
      'اسم الزبون',
      'هاتف الزبون',
      'اسم المالك',
      'تاريخ الوصول',
      'تاريخ المغادرة',
      'الإجمالي (د.ع)',
      'العربون (د.ع)',
      'المتبقي (د.ع)',
      'الحالة',
    ];
    final buffer = StringBuffer(utf8Bom);
    buffer.writeln(headers.map(_escape).join(','));

    for (final b in bookings) {
      final total = (b['total'] ?? b['price'] ?? 0) as num;
      final deposit = (b['deposit'] ?? 0) as num;
      final paid = (b['paid'] ?? deposit) as num;
      final remaining = total - paid;
      final row = [
        b['id'] ?? b['bookingId'] ?? '',
        _formatDate(b['createdAt']),
        b['venueName'] ?? b['venueId'] ?? '',
        _translateCategory(b['category']),
        b['customerName'] ?? b['guestName'] ?? '',
        b['customerPhone'] ?? b['phone'] ?? '',
        b['ownerName'] ?? b['ownerId'] ?? '',
        _formatDate(b['start'] ?? b['startDate']),
        _formatDate(b['end'] ?? b['endDate']),
        total,
        deposit,
        remaining > 0 ? remaining : 0,
        _translateStatus(b['status']),
      ];
      buffer.writeln(row.map(_escape).join(','));
    }
    return buffer.toString();
  }

  /// Computes accurate monetary amount for a booking_ledger entry.
  static int _ledgerEntryAmount(Map<String, dynamic> e) {
    final direct = (e['amount'] as num?)?.toInt();
    if (direct != null && direct != 0) return direct;
    final dep = (e['depositCollected'] as num?)?.toInt() ?? 0;
    final ref = (e['refundPaid'] as num?)?.toInt() ?? 0;
    final own = (e['ownerPaid'] as num?)?.toInt() ?? 0;
    final comm = (e['platformCommission'] as num?)?.toInt() ?? 0;
    if (dep != 0) return dep;
    if (ref != 0) return ref;
    if (own != 0) return own;
    if (comm != 0) return comm;
    return 0;
  }

  /// Exports financial ledger list to CSV format with UTF-8 BOM and totals row.
  static String generateLedgerCsv(List<Map<String, dynamic>> entries) {
    final headers = [
      'معرف القيد',
      'التاريخ',
      'رقم الحجز',
      'نوع العملية',
      'المبلغ (د.ع)',
      'عربون محصّل',
      'استرداد مدفوع',
      'مستحقات المالك',
      'عمولة المنصة',
      'المرجع المحاسبي',
      'المراجع المالي',
    ];
    final buffer = StringBuffer(utf8Bom);
    buffer.writeln(headers.map(_escape).join(','));

    int totalDeposit = 0;
    int totalRefund = 0;
    int totalOwner = 0;
    int totalCommission = 0;

    for (final e in entries) {
      final dep = (e['depositCollected'] as num?)?.toInt() ?? 0;
      final ref = (e['refundPaid'] as num?)?.toInt() ?? 0;
      final own = (e['ownerPaid'] as num?)?.toInt() ?? 0;
      final comm = (e['platformCommission'] as num?)?.toInt() ?? 0;
      totalDeposit += dep;
      totalRefund += ref;
      totalOwner += own;
      totalCommission += comm;

      final row = [
        e['id'] ?? '',
        _formatDate(e['timestamp'] ?? e['createdAt']),
        e['bookingId'] ?? '',
        _translateLedgerType(e['action'] ?? e['type']),
        _ledgerEntryAmount(e),
        dep,
        ref,
        own,
        comm,
        e['reference'] ?? e['auditRef'] ?? '',
        e['actorUid'] ?? e['reviewerUid'] ?? e['settledBy'] ?? '',
      ];
      buffer.writeln(row.map(_escape).join(','));
    }

    final summaryRow = [
      'الإجمالي',
      'عدد السجلات: ${entries.length}',
      '',
      '',
      totalDeposit + totalRefund + totalOwner,
      totalDeposit,
      totalRefund,
      totalOwner,
      totalCommission,
      '',
      '',
    ];
    buffer.writeln(summaryRow.map(_escape).join(','));
    return buffer.toString();
  }

  static String _sanitizeFileName(String raw) {
    final cleaned = raw
        .trim()
        .replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_')
        .replaceAll(RegExp(r'_+'), '_');
    if (cleaned.isEmpty) {
      return 'aqar_export_${DateTime.now().millisecondsSinceEpoch}.csv';
    }
    return cleaned.endsWith('.csv') ? cleaned : '$cleaned.csv';
  }

  static Future<File> saveCsvFile({
    required String fileName,
    required String csvContent,
  }) async {
    final safeName = _sanitizeFileName(fileName);
    final dir = await getApplicationDocumentsDirectory();
    final exportDir = Directory('${dir.path}/exports');
    if (!await exportDir.exists()) {
      await exportDir.create(recursive: true);
    }
    final file = File('${exportDir.path}/$safeName');
    await file.writeAsString(csvContent, encoding: utf8, flush: true);
    return file;
  }

  static Future<void> exportAndShareCsv(
    BuildContext context, {
    required String fileName,
    required String csvContent,
    required String title,
  }) async {
    final safeName = _sanitizeFileName(fileName);
    try {
      final bytes = Uint8List.fromList(utf8.encode(csvContent));
      if (!context.mounted) return;

      final choice = await showModalBottomSheet<String>(
        context: context,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (sheetCtx) => SafeArea(
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 12),
                  ListTile(
                    leading: const Icon(Icons.save_alt_rounded,
                        color: Color(0xFF0F172A)),
                    title: const Text('حفظ الملف على الجهاز',
                        style: TextStyle(
                            fontFamily: 'Cairo', fontWeight: FontWeight.w700)),
                    subtitle: const Text(
                        'اختر مجلد التنزيلات أو أي مجلد لحفظ ملف CSV مباشرة',
                        style: TextStyle(fontFamily: 'Cairo', fontSize: 12)),
                    onTap: () => Navigator.pop(sheetCtx, 'save'),
                  ),
                  ListTile(
                    leading: const Icon(Icons.share_rounded,
                        color: Color(0xFFC5A16B)),
                    title: const Text('مشاركة الملف',
                        style: TextStyle(
                            fontFamily: 'Cairo', fontWeight: FontWeight.w700)),
                    subtitle: const Text(
                        'إرسال الملف عبر تطبيقات المشاركة أو البريد',
                        style: TextStyle(fontFamily: 'Cairo', fontSize: 12)),
                    onTap: () => Navigator.pop(sheetCtx, 'share'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      if (choice == null || !context.mounted) return;

      if (choice == 'save') {
        final savedPath = await FilePicker.saveFile(
          dialogTitle: title,
          fileName: safeName,
          type: FileType.custom,
          allowedExtensions: const ['csv'],
          bytes: bytes,
        );
        if (savedPath == null || savedPath.trim().isEmpty) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('تم إلغاء حفظ الملف'),
                duration: Duration(seconds: 2),
              ),
            );
          }
          return;
        }
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('تم حفظ ملف CSV بنجاح ($safeName)'),
              backgroundColor: const Color(0xFF10B981),
              duration: const Duration(seconds: 4),
            ),
          );
        }
        return;
      }

      // Share flow using safe application documents file + ShareFileProvider
      final file = await saveCsvFile(fileName: safeName, csvContent: csvContent);
      final result = await Share.shareXFiles(
        [XFile(file.path, mimeType: 'text/csv', name: safeName)],
        subject: title,
      );
      if (context.mounted && result.status == ShareResultStatus.success) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('تمت مشاركة ملف CSV بنجاح ($safeName)'),
            backgroundColor: const Color(0xFF10B981),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('تعذر تصدير أو حفظ الملف: $e'),
            backgroundColor: const Color(0xFFEF4444),
            duration: const Duration(seconds: 4),
          ),
        );
      }
    }
  }
}
