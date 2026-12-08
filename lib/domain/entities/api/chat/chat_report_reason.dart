/// Why a chat or message is reported. [code] is what public.chat_reports stores.
enum ChatReportReason {
  harassment('harassment', 'Harassment or bullying'),
  hate('hate', 'Hate speech'),
  sexual('sexual', 'Sexual content'),
  spam('spam', 'Spam or scam'),
  other('other', 'Something else');

  final String code;
  final String label;

  const ChatReportReason(this.code, this.label);
}
