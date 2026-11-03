import 'package:achievia/domain/entities/api/chat/chat_report_reason.dart';
import 'package:flutter/material.dart';

class ChatReportDraft {
  final ChatReportReason reason;
  final String? details;

  const ChatReportDraft(this.reason, this.details);
}

/// Asks why something is being reported. Null when the user cancels.
Future<ChatReportDraft?> showChatReportDialog(
  BuildContext context, {
  required String title,
}) {
  return showDialog<ChatReportDraft>(
    context: context,
    builder: (_) => _ChatReportDialog(title: title),
  );
}

class _ChatReportDialog extends StatefulWidget {
  final String title;

  const _ChatReportDialog({required this.title});

  @override
  State<_ChatReportDialog> createState() => _ChatReportDialogState();
}

class _ChatReportDialogState extends State<_ChatReportDialog> {
  final _details = TextEditingController();
  ChatReportReason? _reason;

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reason = _reason;

    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            RadioGroup<ChatReportReason>(
              groupValue: reason,
              onChanged: (value) => setState(() => _reason = value),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final option in ChatReportReason.values)
                    RadioListTile<ChatReportReason>(
                      key: ValueKey('chat-report-${option.code}'),
                      value: option,
                      title: Text(option.label),
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('chat-report-details'),
              controller: _details,
              maxLength: 1000,
              maxLines: 3,
              minLines: 1,
              decoration: const InputDecoration(
                labelText: 'Details (optional)',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          key: const ValueKey('chat-report-submit'),
          onPressed: reason == null
              ? null
              : () {
                  final details = _details.text.trim();
                  Navigator.of(context).pop(
                    ChatReportDraft(reason, details.isEmpty ? null : details),
                  );
                },
          child: const Text('Send report'),
        ),
      ],
    );
  }
}
