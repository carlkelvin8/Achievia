import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:achievia/core/utils/mother_notes_pdf_export.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Mother Notes copies are watermarked and password protected', (
    _,
  ) async {
    final source = _createSourcePdf(pageCount: 2);
    const password = 'RMT-20001012';

    final protected = await createProtectedMotherNotesCopy(
      source: source,
      fullName: 'Maria Dela Cruz',
      userPassword: password,
    );

    expect(
      () => PdfDocument(inputBytes: protected, password: 'RMT-20001013'),
      throwsA(anything),
    );

    final document = PdfDocument(inputBytes: protected, password: password);
    addTearDown(document.dispose);
    expect(document.pages.count, 2);

    final extractor = PdfTextExtractor(document);
    for (var pageIndex = 0; pageIndex < document.pages.count; pageIndex++) {
      final lines = extractor.extractTextLines(
        startPageIndex: pageIndex,
        endPageIndex: pageIndex,
      );
      final watermark = lines.singleWhere(
        (line) =>
            line.text.contains('This is a personal copy of Maria Dela Cruz'),
      );
      final copyright = lines.singleWhere(
        (line) => line.text.contains('© 2026 Achievia. All rights reserved.'),
      );

      expect(watermark.bounds.bottom, lessThanOrEqualTo(copyright.bounds.top));
      expect(
        copyright.bounds.top - watermark.bounds.bottom,
        lessThanOrEqualTo(6),
      );
    }
  });
}

Uint8List _createSourcePdf({required int pageCount}) {
  final document = PdfDocument();
  final font = PdfStandardFont(PdfFontFamily.helvetica, 9);

  for (var pageIndex = 0; pageIndex < pageCount; pageIndex++) {
    final page = document.pages.add();
    final size = page.getClientSize();
    page.graphics.drawString(
      'Subject notes page ${pageIndex + 1}',
      font,
      bounds: const Rect.fromLTWH(20, 24, 240, 20),
    );
    page.graphics.drawString(
      '© 2026 Achievia. All rights reserved.',
      font,
      bounds: Rect.fromLTWH(12, size.height - 25, size.width - 24, 12),
      format: PdfStringFormat(alignment: PdfTextAlignment.center),
    );
  }

  try {
    return Uint8List.fromList(document.saveSync());
  } finally {
    document.dispose();
  }
}
