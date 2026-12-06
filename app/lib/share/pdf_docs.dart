// A bill (S23) and a customer's statement (S28) as PDF files the owner can send on WhatsApp or
// save (owner: Dhruv). Every number is printed as the Ledger API sent it, through the same
// display formatting as the screens; nothing is added up here (rule 3). Fonts are the app's own
// Noto set, so the rupee sign and Hindi, Tamil and Telugu names print.

import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../ledger/ledger_reads.dart';
import '../ui/display_format.dart';

/// The fonts, loaded once from the app bundle.
class PdfFonts {
  PdfFonts._(this.regular, this.bold, this.fallback);

  final pw.Font regular;
  final pw.Font bold;
  final List<pw.Font> fallback;

  static PdfFonts? _loaded;

  static Future<PdfFonts> load([AssetBundle? bundle]) async {
    final cached = _loaded;
    if (cached != null && bundle == null) return cached;
    final b = bundle ?? rootBundle;
    Future<pw.Font> font(String name) async =>
        pw.Font.ttf(await b.load('assets/fonts/$name.ttf'));
    final fonts = PdfFonts._(
      await font('NotoSans-Regular'),
      await font('NotoSans-Bold'),
      [
        await font('NotoSansDevanagari-Regular'),
        await font('NotoSansTamil-Regular'),
        await font('NotoSansTelugu-Regular'),
      ],
    );
    if (bundle == null) _loaded = fonts;
    return fonts;
  }

  pw.ThemeData get theme =>
      pw.ThemeData.withFont(base: regular, bold: bold, fontFallback: fallback);
}

const _muted = PdfColor.fromInt(0xFF5B6472);
const _line = PdfColor.fromInt(0xFFDDE1E7);
const _tint = PdfColor.fromInt(0xFFF1F4F8);

/// "bill-meena-didi-3-dec-2026.pdf": safe on every phone and in WhatsApp.
String pdfFileName(String kind, String? who, DateTime when) {
  final name = (who ?? 'cash-sale')
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  final date = formatBillTime(
    when,
  ).split(',').first.toLowerCase().replaceAll(' ', '-');
  return '$kind-${name.isEmpty ? 'customer' : name}-$date.pdf';
}

/// One saved sale, as the customer would see it on the counter.
Future<Uint8List> billPdf(Bill bill, {PdfFonts? fonts}) async {
  final f = fonts ?? await PdfFonts.load();
  final doc = pw.Document(theme: f.theme, title: 'Bill', author: bill.shopName);
  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a5,
      margin: const pw.EdgeInsets.all(28),
      build: (_) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          _header(bill.shopName, 'Bill'),
          pw.SizedBox(height: 10),
          _pair(bill.customer ?? 'Cash sale', formatBillTime(bill.time)),
          pw.Text(
            'Entered by ${bill.enteredBy}',
            style: const pw.TextStyle(fontSize: 9, color: _muted),
          ),
          pw.SizedBox(height: 12),
          pw.TableHelper.fromTextArray(
            headers: ['Item', 'Qty', 'Price', 'Amount'],
            data: [
              for (final i in bill.items)
                [
                  i.name,
                  i.qty,
                  formatRupees(i.unitPrice),
                  formatRupees(i.lineTotal),
                ],
            ],
            border: null,
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
            headerDecoration: const pw.BoxDecoration(color: _tint),
            cellAlignments: {
              1: pw.Alignment.centerRight,
              2: pw.Alignment.centerRight,
              3: pw.Alignment.centerRight,
            },
            rowDecoration: const pw.BoxDecoration(
              border: pw.Border(bottom: pw.BorderSide(color: _line)),
            ),
          ),
          pw.SizedBox(height: 10),
          _pair(
            'Total · ${bill.payment.label}',
            formatRupees(bill.total),
            big: true,
          ),
          if (bill.previousDue != null ||
              bill.thisCredit != null ||
              bill.totalDue != null) ...[
            pw.SizedBox(height: 12),
            pw.Container(
              padding: const pw.EdgeInsets.all(10),
              decoration: const pw.BoxDecoration(color: _tint),
              child: pw.Column(
                children: [
                  if (bill.previousDue != null)
                    _pair('Previous due', formatRupees(bill.previousDue!)),
                  if (bill.thisCredit != null)
                    _pair('This credit', formatRupees(bill.thisCredit!)),
                  if (bill.totalDue != null)
                    _pair(
                      'Total due now',
                      formatRupees(bill.totalDue!),
                      big: true,
                    ),
                ],
              ),
            ),
          ],
          pw.Spacer(),
          _footer(),
        ],
      ),
    ),
  );
  return doc.save();
}

/// Every line that moved the customer's due, oldest first, with the due after each.
Future<Uint8List> statementPdf(
  CustomerStatement s, {
  required String shopName,
  required DateTime printedAt,
  PdfFonts? fonts,
}) async {
  final f = fonts ?? await PdfFonts.load();
  final doc = pw.Document(theme: f.theme, title: 'Statement', author: shopName);
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(32),
      footer: (context) => pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          _footer(),
          pw.Text(
            'Page ${context.pageNumber} of ${context.pagesCount}',
            style: const pw.TextStyle(fontSize: 8, color: _muted),
          ),
        ],
      ),
      build: (_) => [
        _header(shopName, 'Customer statement'),
        pw.SizedBox(height: 10),
        _pair(s.name, 'As of ${formatBillTime(printedAt)}'),
        pw.SizedBox(height: 8),
        pw.Container(
          padding: const pw.EdgeInsets.all(10),
          decoration: const pw.BoxDecoration(color: _tint),
          child: pw.Column(
            children: [
              _pair('Total due now', formatRupees(s.due), big: true),
              _pair('Credit limit', formatRupees(s.limit)),
            ],
          ),
        ),
        pw.SizedBox(height: 14),
        if (s.lines.isEmpty)
          pw.Text('No entries yet.', style: const pw.TextStyle(color: _muted))
        else
          pw.TableHelper.fromTextArray(
            headers: ['Date', 'Entry', 'Items', 'Amount', 'Due after'],
            data: [
              for (final l in s.lines)
                [
                  formatBillTime(l.time),
                  _kind(l),
                  l.items.map((i) => '${i.name} × ${i.qty}').join(', '),
                  _signed(l),
                  formatRupees(l.runningDue),
                ],
            ],
            border: null,
            headerStyle: pw.TextStyle(
              fontWeight: pw.FontWeight.bold,
              fontSize: 9,
            ),
            cellStyle: const pw.TextStyle(fontSize: 9),
            headerDecoration: const pw.BoxDecoration(color: _tint),
            columnWidths: {
              0: const pw.FixedColumnWidth(108),
              1: const pw.FixedColumnWidth(70),
              2: const pw.FlexColumnWidth(),
              3: const pw.FixedColumnWidth(64),
              4: const pw.FixedColumnWidth(64),
            },
            cellAlignments: {
              3: pw.Alignment.centerRight,
              4: pw.Alignment.centerRight,
            },
            rowDecoration: const pw.BoxDecoration(
              border: pw.Border(bottom: pw.BorderSide(color: _line)),
            ),
          ),
      ],
    ),
  );
  return doc.save();
}

String _kind(StatementLine l) {
  final kind = switch (l.kind) {
    'opening' => 'Opening due',
    'sale' => 'Sale',
    'payment' => 'Paid',
    'undo' => 'Undone',
    final other => other,
  };
  return l.approvedBy == null
      ? '$kind\nby ${l.enteredBy}'
      : '$kind\nby ${l.enteredBy}, ok ${l.approvedBy}';
}

/// A payment lowers the due, so it shows with a minus; the amount itself is as sent. Other lines
/// show the amount plainly: "Due after" says what each did to the due.
String _signed(StatementLine l) => l.kind == 'payment'
    ? '− ${formatRupees(l.amount)}'
    : formatRupees(l.amount);

pw.Widget _header(String shop, String what) => pw.Column(
  crossAxisAlignment: pw.CrossAxisAlignment.start,
  children: [
    pw.Text(
      shop,
      style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
    ),
    pw.Text(what, style: const pw.TextStyle(fontSize: 11, color: _muted)),
    pw.Divider(color: _line),
  ],
);

pw.Widget _pair(String left, String right, {bool big = false}) {
  final style = pw.TextStyle(
    fontSize: big ? 13 : 10,
    fontWeight: big ? pw.FontWeight.bold : pw.FontWeight.normal,
  );
  return pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 2),
    child: pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Expanded(child: pw.Text(left, style: style)),
        pw.Text(right, style: style),
      ],
    ),
  );
}

pw.Widget _footer() => pw.Text(
  'Made with Vocal Vyapar',
  style: const pw.TextStyle(fontSize: 8, color: _muted),
);
