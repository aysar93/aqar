import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

/// Exports Representatives System reports in both Excel-compatible UTF-8 BOM CSV
/// and Arabic RTL PDF (using bundled Cairo/Tajawal app fonts).
class RepresentativeExportService {
  static String _csvCell(dynamic v) {
    final s = (v ?? '').toString().replaceAll('"', '""');
    return '"$s"';
  }

  static Future<void> exportExcelCsv({
    required BuildContext context,
    required String fileName,
    required List<String> headers,
    required List<List<dynamic>> rows,
    required String shareTitle,
  }) async {
    final buf = StringBuffer('\uFEFF');
    buf.writeln(headers.map(_csvCell).join(','));
    for (final row in rows) {
      buf.writeln(row.map(_csvCell).join(','));
    }
    final dir = await getTemporaryDirectory();
    final safeName = fileName.endsWith('.csv') ? fileName : '$fileName.csv';
    final file = File('${dir.path}/$safeName');
    await file.writeAsBytes(utf8.encode(buf.toString()), flush: true);
    await Share.shareXFiles([
      XFile(file.path, mimeType: 'text/csv'),
    ], subject: shareTitle);
  }

  static Future<void> exportArabicPdf({
    required BuildContext context,
    required String fileName,
    required String reportTitle,
    required String subtitle,
    required List<String> headers,
    required List<List<String>> rows,
    Map<String, String> summaryMetrics = const {},
  }) async {
    pw.Font? regularFont;
    pw.Font? boldFont;
    try {
      final regBytes = await rootBundle.load(
        'assets/fonts/Tajawal-Regular.ttf',
      );
      final boldBytes = await rootBundle.load('assets/fonts/Tajawal-Bold.ttf');
      regularFont = pw.Font.ttf(regBytes);
      boldFont = pw.Font.ttf(boldBytes);
    } catch (_) {
      final cairoBytes = await rootBundle.load('assets/fonts/Cairo.ttf');
      regularFont = pw.Font.ttf(cairoBytes);
      boldFont = regularFont;
    }

    final pdf = pw.Document();
    const navy = PdfColor.fromInt(0xFF0F172A);
    const gold = PdfColor.fromInt(0xFFC5A16B);
    const pearl = PdfColor.fromInt(0xFFF8FAFC);

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        textDirection: pw.TextDirection.rtl,
        theme: pw.ThemeData.withFont(base: regularFont, bold: boldFont),
        build: (_) => [
          pw.Container(
            padding: const pw.EdgeInsets.all(14),
            decoration: pw.BoxDecoration(
              color: navy,
              borderRadius: pw.BorderRadius.circular(8),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  'عقارات الانبار — $reportTitle',
                  style: const pw.TextStyle(
                    color: gold,
                    fontSize: 16,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.SizedBox(height: 4),
                pw.Text(
                  subtitle,
                  style: const pw.TextStyle(color: pearl, fontSize: 10),
                ),
              ],
            ),
          ),
          if (summaryMetrics.isNotEmpty) ...[
            pw.SizedBox(height: 12),
            pw.Wrap(
              spacing: 10,
              runSpacing: 8,
              children: summaryMetrics.entries
                  .map(
                    (e) => pw.Container(
                      padding: const pw.EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: pw.BoxDecoration(
                        border: pw.Border.all(color: gold),
                        borderRadius: pw.BorderRadius.circular(6),
                      ),
                      child: pw.Text(
                        '${e.key}: ${e.value}',
                        style: const pw.TextStyle(fontSize: 10),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ],
          pw.SizedBox(height: 14),
          pw.TableHelper.fromTextArray(
            headers: headers.reversed.toList(),
            data: rows.map((r) => r.reversed.toList()).toList(),
            headerStyle: const pw.TextStyle(
              color: pearl,
              fontWeight: pw.FontWeight.bold,
              fontSize: 9,
            ),
            headerDecoration: const pw.BoxDecoration(color: navy),
            cellStyle: const pw.TextStyle(fontSize: 8.5),
            cellAlignment: pw.Alignment.centerRight,
            oddRowDecoration: const pw.BoxDecoration(color: pearl),
          ),
        ],
      ),
    );

    final dir = await getTemporaryDirectory();
    final safeName = fileName.endsWith('.pdf') ? fileName : '$fileName.pdf';
    final file = File('${dir.path}/$safeName');
    await file.writeAsBytes(await pdf.save(), flush: true);
    await Share.shareXFiles([
      XFile(file.path, mimeType: 'application/pdf'),
    ], subject: reportTitle);
  }
}
