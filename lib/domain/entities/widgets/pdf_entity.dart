class PdfEntity {
  final String text;
  final String content;
  final String? fileUrl;
  final int? subjectId;
  final String? subjectTitle;

  PdfEntity({
    required this.text,
    this.content = '',
    this.fileUrl,
    this.subjectId,
    this.subjectTitle,
  });

  PdfEntity copyWith({String? subjectTitle}) => PdfEntity(
    text: text,
    content: content,
    fileUrl: fileUrl,
    subjectId: subjectId,
    subjectTitle: subjectTitle ?? this.subjectTitle,
  );
}
