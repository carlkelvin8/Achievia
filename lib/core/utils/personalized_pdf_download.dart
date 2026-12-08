import 'package:achievia/core/utils/mother_notes_pdf_export.dart';
import 'package:file_saver/file_saver.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

class PersonalizedPdfDownloadException implements Exception {
  final String message;

  const PersonalizedPdfDownloadException(this.message);

  @override
  String toString() => message;
}

/// Creates and saves a personalized, password-protected PDF from an
/// authorized source URL. The birthday is read from the signed-in profile row
/// rather than user-editable authentication metadata.
Future<String> downloadPersonalizedPdf({
  required Uri sourceUri,
  required String title,
  required String fullName,
}) async {
  final userId = Supabase.instance.client.auth.currentUser?.id;
  if (userId == null || userId.isEmpty) {
    throw const PersonalizedPdfDownloadException(
      'Sign in again to download this PDF.',
    );
  }
  if (fullName.trim().isEmpty) {
    throw const PersonalizedPdfDownloadException(
      'Your registered name is unavailable. Contact an administrator.',
    );
  }

  final row = await Supabase.instance.client
      .from('profiles')
      .select('birth_date')
      .eq('id', userId)
      .maybeSingle();
  final rawBirthDate = row?['birth_date']?.toString();
  final birthday = rawBirthDate == null
      ? null
      : DateTime.tryParse(rawBirthDate);
  if (birthday == null) {
    throw const PersonalizedPdfDownloadException(
      'Your registered birthday is missing. Contact an administrator.',
    );
  }
  final password =
      'RMT-${birthday.year.toString().padLeft(4, '0')}'
      '${birthday.month.toString().padLeft(2, '0')}'
      '${birthday.day.toString().padLeft(2, '0')}';

  final client = http.Client();
  try {
    final response = await client.get(sourceUri);
    if (response.statusCode != 200 || !_looksLikePdf(response.bodyBytes)) {
      throw const PersonalizedPdfDownloadException(
        'The source PDF could not be downloaded. Please try again.',
      );
    }
    final protectedBytes = await createProtectedMotherNotesCopy(
      source: Uint8List.fromList(response.bodyBytes),
      fullName: fullName.trim(),
      userPassword: password,
    );
    final fileName = _safePdfName(title);
    final isMobile =
        defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
    final savedLocation = kIsWeb || !isMobile
        ? await FileSaver.instance.saveFile(
            name: fileName,
            bytes: protectedBytes,
            ext: 'pdf',
            mimeType: MimeType.pdf,
          )
        : await FileSaver.instance.saveAs(
            name: fileName,
            bytes: protectedBytes,
            ext: 'pdf',
            mimeType: MimeType.pdf,
          );
    if (savedLocation == null) return 'Download cancelled.';
    return 'Saved $fileName.pdf. Password: $password';
  } finally {
    client.close();
  }
}

bool _looksLikePdf(Uint8List bytes) =>
    bytes.length >= 5 && String.fromCharCodes(bytes.take(5)) == '%PDF-';

String _safePdfName(String title) {
  final safe = title.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_').trim();
  return safe.isEmpty ? 'Achievia Study Notes' : safe;
}
