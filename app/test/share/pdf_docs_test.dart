// The bill and statement PDFs build with the app's fonts and every line the server sent.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/account/account_api.dart';
import 'package:vocal_vyapar/ledger/ledger_reads.dart';
import 'package:vocal_vyapar/ledger/sample_ledger.dart';
import 'package:vocal_vyapar/share/pdf_docs.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final when = DateTime(2026, 12, 6, 10, 15);

  test('file names are plain and dated', () {
    expect(
      pdfFileName('bill', 'Meena didi', when),
      'bill-meena-didi-6-dec-2026.pdf',
    );
    expect(pdfFileName('bill', null, when), 'bill-cash-sale-6-dec-2026.pdf');
    expect(
      pdfFileName('statement', 'लक्ष्मी', when),
      'statement-customer-6-dec-2026.pdf',
    );
  });

  test('a bill PDF builds', () async {
    final bill = Bill(
      shopName: 'Sharma Kirana Store',
      time: when,
      enteredBy: 'Pannalal',
      customer: 'Meena didi',
      items: const [
        BillItem(
          name: 'Water bottle 1 L',
          qty: '2',
          unitPrice: '20.00',
          lineTotal: '40.00',
        ),
        BillItem(
          name: 'Parle-G',
          qty: '5',
          unitPrice: '10.00',
          lineTotal: '50.00',
        ),
      ],
      total: '90.00',
      payment: PaymentKind.credit,
      previousDue: '550.00',
      thisCredit: '90.00',
      totalDue: '640.00',
    );
    final bytes = await billPdf(bill, fonts: await PdfFonts.load());
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    _keep('bill.pdf', bytes);
  });

  test('a long statement runs over pages', () async {
    final sample = await SampleLedgerReads(
      role: ShopRole.owner,
      now: () => when,
    ).statement('c-meena');
    final lines = [for (var i = 0; i < 60; i++) ...sample.lines];
    final s = CustomerStatement(
      name: sample.name,
      due: sample.due,
      limit: sample.limit,
      lines: lines,
    );
    final bytes = await statementPdf(
      s,
      shopName: 'Sharma Kirana Store',
      printedAt: when,
      fonts: await PdfFonts.load(),
    );
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    _keep('statement.pdf', bytes);
  });
}

/// Set PDF_OUT to a folder to keep the files and look at them.
void _keep(String name, List<int> bytes) {
  final out = Platform.environment['PDF_OUT'];
  if (out != null) File('$out/$name').writeAsBytesSync(bytes);
}
