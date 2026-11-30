import 'dart:async';

import 'package:achievia/core/utils/snack_bar_utils.dart';
import 'package:achievia/domain/entities/api/chat/chat_conversation_entity.dart';
import 'package:achievia/domain/entities/api/chat/chat_message_entity.dart';
import 'package:achievia/presentation/provider/chat/chat_provider.dart';
import 'package:achievia/presentation/provider/chat/chat_inbox_provider.dart';
import 'package:achievia/presentation/widgets/chat/chat_bubble.dart';
import 'package:achievia/presentation/widgets/chat/chat_composer.dart';
import 'package:achievia/presentation/widgets/chat/chat_report_dialog.dart';
import 'package:achievia/presentation/widgets/placeholder_gestures/dialog_builder.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:achievia/presentation/provider/auth/account_scope.dart';

class ChatThreadScreen extends ConsumerStatefulWidget {
  final ChatConversationEntity conversation;

  const ChatThreadScreen({super.key, required this.conversation});

  @override
  ConsumerState<ChatThreadScreen> createState() => _ChatThreadScreenState();
}

class _ChatThreadScreenState extends ConsumerState<ChatThreadScreen> {
  ChatConversationEntity get conversation => widget.conversation;
  late final AppLifecycleListener _lifecycle;
  late final VisibleChatNotifier _visibility;
  Timer? _readRetry;
  String? _acknowledgedMessageId;
  bool _markingRead = false;
  final _scrollController = ScrollController();
  int _receiptGeneration = 0;
  String? _receiptAccountId;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _visibility = ref.read(visibleChatProvider.notifier);
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (!mounted) return;
        unawaited(
          ref.read(chatThreadProvider(conversation.id).notifier).load(),
        );
        unawaited(_markVisibleRead());
      },
      onHide: _clearVisible,
      onInactive: _clearVisible,
    );
  }

  void _clearVisible() => _visibility.clear(conversation.id);

  @override
  void didUpdateWidget(covariant ChatThreadScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.conversation.id != conversation.id) {
      _resetReceipts();
      final oldId = oldWidget.conversation.id;
      Future.microtask(() => _visibility.clear(oldId));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scrollController.hasClients) {
          _scrollController.jumpTo(0);
        }
      });
    }
  }

  void _resetReceipts() {
    _receiptGeneration++;
    _acknowledgedMessageId = null;
    _markingRead = false;
    _readRetry?.cancel();
  }

  void _onScroll() {
    // The list is reversed: its minimum extent shows the latest message.
    if (_scrollController.hasClients &&
        _scrollController.offset <=
            _scrollController.position.minScrollExtent + 1) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_markVisibleRead());
      });
    }
  }

  @override
  void dispose() {
    _readRetry?.cancel();
    _lifecycle.dispose();
    _scrollController.dispose();
    // Use the saved notifier: WidgetRef is already unsafe during disposal.
    final id = conversation.id;
    Future.microtask(() => _visibility.clear(id));
    super.dispose();
  }

  Future<void> _markVisibleRead() async {
    if (!mounted) return;
    final accountId = ref.read(activeAccountIdProvider).value;
    if (_receiptAccountId != accountId) {
      _resetReceipts();
      _receiptAccountId = accountId;
    }
    if (accountId == null) {
      _clearVisible();
      return;
    }
    final foreground = WidgetsBinding.instance.lifecycleState;
    if (!(ModalRoute.isCurrentOf(context) ?? true) ||
        (foreground != null && foreground != AppLifecycleState.resumed)) {
      _clearVisible();
      return;
    }
    ref.read(visibleChatProvider.notifier).setVisible(conversation.id);
    final state = ref.read(chatThreadProvider(conversation.id));
    if (_markingRead ||
        !state.hasLoadedHistory ||
        state.messages.isEmpty ||
        !_scrollController.hasClients ||
        _scrollController.offset >
            _scrollController.position.minScrollExtent + 1) {
      return;
    }
    final messageId = state.messages.last.id;
    if (_acknowledgedMessageId == messageId) return;
    _markingRead = true;
    final generation = _receiptGeneration;
    final conversationId = conversation.id;
    bool isCurrent() =>
        mounted &&
        generation == _receiptGeneration &&
        conversation.id == conversationId &&
        ref.read(activeAccountIdProvider).value == accountId;
    var succeeded = false;
    try {
      await ref.read(chatUseCaseProvider).markRead(conversationId, messageId);
      if (!isCurrent()) return;
      _acknowledgedMessageId = messageId;
      succeeded = true;
      ref.invalidate(chatUnreadCountsProvider);
    } catch (_) {
      // Keep the server's unread count until this receipt has really succeeded.
      if (!isCurrent()) return;
      _readRetry?.cancel();
      if (mounted) {
        _readRetry = Timer(
          const Duration(seconds: 10),
          () => unawaited(_markVisibleRead()),
        );
      }
    } finally {
      if (isCurrent()) {
        _markingRead = false;
        if (succeeded) unawaited(_markVisibleRead());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // Runs after the messages were rendered, never before a successful load.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => unawaited(_markVisibleRead()),
    );
    final provider = chatThreadProvider(conversation.id);
    final state = ref.watch(provider);
    final notifier = ref.read(provider.notifier);
    final currentUserId = ref.watch(activeAccountIdProvider).value;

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
              controller: _scrollController,
              isLoading: state.isLoading,
              hasError: state.errorMessage != null,
              hasLoadedHistory: state.hasLoadedHistory,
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
  final ScrollController controller;
  final bool isLoading;
  final bool hasError;
  final bool hasLoadedHistory;
  final List<ChatMessageEntity> messages;
  final String? currentUserId;
  final ValueChanged<ChatMessageEntity> onReportMessage;

  const _MessageList({
    required this.controller,
    required this.isLoading,
    required this.hasError,
    required this.hasLoadedHistory,
    required this.messages,
    required this.currentUserId,
    required this.onReportMessage,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    if (isLoading && messages.isEmpty && !hasLoadedHistory) {
      return const Center(child: CircularProgressIndicator());
    }

    if (messages.isEmpty && hasLoadedHistory && !hasError) {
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
      controller: controller,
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
