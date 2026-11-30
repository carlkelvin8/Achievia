import 'package:achievia/presentation/provider/chat/chat_inbox_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:achievia/core/constants/routers/route_constants.dart';
import 'package:achievia/core/utils/time_ago_formatter.dart';
import 'package:achievia/domain/entities/api/chat/chat_conversation_entity.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

class MessageListItem extends ConsumerWidget {
  final List<ChatConversationEntity> conversations;

  const MessageListItem({super.key, required this.conversations});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unreadCounts = ref.watch(chatDisplayedUnreadCountsProvider);
    if (conversations.isEmpty) {
      return Center(
        child: Text(
          'No conversations yet',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    return ListView.separated(
      itemCount: conversations.length,
      separatorBuilder: (context, index) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final conversation = conversations[index];
        final unread = unreadCounts[conversation.id] ?? 0;
        final latestMessage = conversation.latestMessage?.trim();

        return ListTile(
          tileColor: unread > 0
              ? Theme.of(
                  context,
                ).colorScheme.primaryContainer.withValues(alpha: 0.25)
              : null,
          leading: CircleAvatar(
            backgroundColor: Theme.of(
              context,
            ).colorScheme.primary.withValues(alpha: 0.1),
            backgroundImage: conversation.profileImage == null
                ? null
                : NetworkImage(conversation.profileImage!),
            onBackgroundImageError: conversation.profileImage == null
                ? null
                : (_, _) {},
            child: conversation.profileImage == null
                ? Text(
                    _avatarInitial(conversation.title),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.primary,
                      fontWeight: FontWeight.w500,
                    ),
                  )
                : null,
          ),
          title: Text(
            conversation.title,
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
              fontWeight: unread > 0 ? FontWeight.w700 : FontWeight.w500,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            latestMessage == null || latestMessage.isEmpty
                ? 'Open conversation'
                : latestMessage,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (conversation.lastMessageAt != null)
                Text(
                  TimeAgoFormatter.format(conversation.lastMessageAt!),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              if (unread > 0) ...[
                const SizedBox(height: 4),
                Badge.count(count: unread),
              ],
            ],
          ),
          onTap: () {
            context.push(RouteConstants.chatThread, extra: conversation);
          },
        );
      },
    );
  }

  String _avatarInitial(String title) {
    final trimmedTitle = title.trim();
    if (trimmedTitle.isEmpty) {
      return '?';
    }

    return trimmedTitle.characters.first.toUpperCase();
  }
}
