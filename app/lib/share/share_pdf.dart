// Hands a PDF to the phone's share sheet (owner: Dhruv): WhatsApp, Save to Files, Drive, email.
// On the web the browser downloads it. No storage permission is needed for either.
import 'dart:typed_data';

import 'package:share_plus/share_plus.dart';

/// Shares [bytes] as [fileName]. Swappable in tests.
typedef PdfSharer = Future<void> Function(Uint8List bytes, String fileName);

Future<void> sharePdf(Uint8List bytes, String fileName) async {
  await SharePlus.instance.share(
    ShareParams(
      files: [
        XFile.fromData(bytes, mimeType: 'application/pdf', name: fileName),
      ],
      fileNameOverrides: [fileName],
      downloadFallbackEnabled: true,
    ),
  );
}
