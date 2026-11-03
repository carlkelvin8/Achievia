import 'package:achievia/core/utils/snack_bar_utils.dart';
import 'package:achievia/domain/entities/api/chat/chat_conversation_entity.dart';
import 'package:achievia/domain/entities/api/chat/chat_message_entity.dart';
import 'package:achievia/presentation/provider/chat/chat_provider.dart';
import 'package:achievia/presentation/widgets/chat/chat_bubble.dart';
import 'package:achievia/presentation/widgets/chat/chat_composer.dart';
import 'package:achievia/presentation/widgets/chat/chat_report_dialog.dart';
import 'package:achievia/presentation/widgets/placeholder_gestures/dialog_builder.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class ChatThreadScreen extends ConsumerWidget {
  final ChatConversationEntity conversation;

  const ChatThreadScreen({super.key, required this.conversation});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = chatThreadProvider(conversation.id);
    final state = ref.watch(provider);
    final notifier = ref.read(provider.notifier);
    final currentUserId = Supabase.instance.client.auth.currentUser?.id;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            CircleAvatar(
              radius: 16,
              backgroundImage: conversation.profileImage == null
                  ? null
                  : NetworkImage(conversation.profileImage!),
              onBackgroundImageError: conversation.profileImage == null
                  ? null
                  : (_, _) {},
              child: conversation.profileImage == null
                  ? Text(
                      conversation.title.trim().isEmpty
                          ? '?'
                          : conversation.title
                                .trim()
                                .characters
                                .first
                                .toUpperCase(),
                    )
                  : null,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(conversation.title, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
        actions: [
          if (conversation.type == ChatConversationType.direct)
            PopupMenuButton<_ChatMenuAction>(
              key: const ValueKey('chat-thread-menu'),
              tooltip: 'Chat options',
              onSelected: (action) => switch (action) {
                _ChatMenuAction.report => _report(context, notifier),
                _ChatMenuAction.block => _block(context, notifier),
                _ChatMenuAction.unblock => _unblock(context, notifier),
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: _ChatMenuAction.report,
                  child: Text('Report'),
                ),
                if (state.isBlockedByMe)
                  const PopupMenuItem(
                    value: _ChatMenuAction.unblock,
                    child: Text('Unblock'),
                  )
                else
                  const PopupMenuItem(
                    value: _ChatMenuAction.block,
                    child: Text('Block'),
                  ),
              ],
            ),
        ],
      ),
      body: Column(
        children: [
          if (state.errorMessage != null)
            MaterialBanner(
              content: Text(state.errorMessage!),
              actions: [
                TextButton(
                  onPressed: notifier.load,
                  child: const Text('Retry'),
                ),
              ],
            ),
          Expanded(
            child: _MessageList(
              isLoading: state.isLoading,
              messages: state.messages,
              currentUserId: currentUserId,
              onReportMessage: (message) =>
                  _reportMessage(context, notifier, message),
            ),
          ),
          if (state.isBlockedByMe)
            const _BlockedNotice()
          else ...[
            if (state.isAnyoneTyping) _TypingIndicator(conversation.title),
            ChatComposer(
              controller: notifier.composerController,
              isSending: state.isSending,
              onSend: notifier.send,
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _report(
    BuildContext context,
    ChatThreadNotifier notifier,
  ) async {
    final draft = await showChatReportDialog(
      context,
      title: 'Report ${conversation.title}',
    );
    if (draft == null) return;
    final sent = await notifier.report(draft.reason, details: draft.details);
    if (sent && context.mounted) {
      AppToast.showSuccess(context, _reportSentMessage);
    }
  }

  Future<void> _reportMessage(
    BuildContext context,
    ChatThreadNotifier notifier,
    ChatMessageEntity message,
  ) async {
    final draft = await showChatReportDialog(context, title: 'Report message');
    if (draft == null) return;
    final sent = await notifier.report(
      draft.reason,
      details: draft.details,
      messageId: message.id,
    );
    if (sent && context.mounted) {
      AppToast.showSuccess(context, _reportSentMessage);
    }
  }

  Future<void> _block(BuildContext context, ChatThreadNotifier notifier) async {
    final confirmed = await DialogBuilder.showConfirmation(
      context: context,
      title: 'Block ${conversation.title}?',
      content:
          'You will not be able to message each other in this chat. They '
          'will not be told that you blocked them.',
      confirmText: 'Block',
      confirmColor: Colors.red,
    );
    if (confirmed != true) return;
    final done = await notifier.setBlocked(true);
    if (done && context.mounted) {
      AppToast.showSuccess(context, '${conversation.title} is blocked.');
    }
  }

  Future<void> _unblock(
    BuildContext context,
    ChatThreadNotifier notifier,
  ) async {
    final done = await notifier.setBlocked(false);
    if (done && context.mounted) {
      AppToast.showSuccess(context, '${conversation.title} is unblocked.');
    }
  }
}

const _reportSentMessage = 'Thanks. Our team will review your report.';

enum _ChatMenuAction { report, block, unblock }

class _BlockedNotice extends StatelessWidget {
  const _BlockedNotice();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          'You blocked this person. Unblock them from the menu to send a '
          'message.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _TypingIndicator extends StatelessWidget {
  final String name;
  const _TypingIndicator(this.name);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: Text(
          '$name is typing...',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            fontStyle: FontStyle.italic,
          ),
        ),
      ),
    );
  }
}

class _MessageList extends StatelessWidget {
  final bool isLoading;
  final List<ChatMessageEntity> messages;
  final String? currentUserId;
  final ValueChanged<ChatMessageEntity> onReportMessage;

  const _MessageList({
    required this.isLoading,
    required this.messages,
    required this.currentUserId,
    required this.onReportMessage,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    if (isLoading && messages.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (messages.isEmpty) {
      return Center(
        child: Text(
          'No messages yet',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    return ListView.separated(
      reverse: true,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
      itemCount: messages.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final message = messages[messages.length - 1 - index];

        final isMine = message.senderId == currentUserId;

        return ChatBubble(
          message: message,
          isMine: isMine,
          onLongPress: isMine ? null : () => onReportMessage(message),
        );
      },
    );
  }
}
