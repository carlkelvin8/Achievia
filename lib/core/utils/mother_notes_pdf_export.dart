import 'dart:math';
import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

/// Adds a page footer and protects an authorized Mother Notes PDF copy.
/// The owner password is generated per file and is never shown or persisted.
Future<Uint8List> createProtectedMotherNotesCopy({
  required Uint8List source,
  required String fullName,
  required String userPassword,
}) {
  final secureRandom = Random.secure();
  final ownerPassword = List.generate(
    48,
    (_) =>
        _ownerPasswordAlphabet[secureRandom.nextInt(
          _ownerPasswordAlphabet.length,
        )],
  ).join();

  return compute(_watermarkAndEncrypt, {
    'source': source,
    'fullName': fullName,
    'userPassword': userPassword,
    'ownerPassword': ownerPassword,
  });
}

const _ownerPasswordAlphabet =
    '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz';

Uint8List _watermarkAndEncrypt(Map<String, Object> arguments) {
  final source = arguments['source']! as Uint8List;
  final fullName = arguments['fullName']! as String;
  final userPassword = arguments['userPassword']! as String;
  final ownerPassword = arguments['ownerPassword']! as String;
  final document = PdfDocument(inputBytes: source);

  try {
    final watermark = 'This is a personal copy of $fullName';
    final font = PdfStandardFont(PdfFontFamily.helvetica, 9);
    final format = PdfStringFormat(
      alignment: PdfTextAlignment.center,
      lineAlignment: PdfVerticalAlignment.middle,
    );

    for (var index = 0; index < document.pages.count; index++) {
      final page = document.pages[index];
      final size = page.getClientSize();
      // Mother Notes copyright notices occupy the bottom margin. Keep the
      // personalized line directly above that notice on every page.
      page.graphics.drawString(
        watermark,
        font,
        brush: PdfSolidBrush(PdfColor(90, 90, 90)),
        bounds: Rect.fromLTWH(12, size.height - 44, size.width - 24, 18),
        format: format,
      );
    }

    document.security
      ..userPassword = userPassword
      ..ownerPassword = ownerPassword
      ..algorithm = PdfEncryptionAlgorithm.aesx256Bit;
    return Uint8List.fromList(document.saveSync());
  } finally {
    document.dispose();
  }
}
