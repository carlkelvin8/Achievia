import 'package:achievia/presentation/provider/chat/chat_inbox_provider.dart';
import 'package:achievia/presentation/provider/chat/chat_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Lives above the router so incoming-message notices also reach other pages.
class ChatNotificationHost extends ConsumerStatefulWidget {
  final Widget child;
  final GlobalKey<ScaffoldMessengerState> messengerKey;
  const ChatNotificationHost({
    super.key,
    required this.child,
    required this.messengerKey,
  });
  @override
  ConsumerState<ChatNotificationHost> createState() =>
      _ChatNotificationHostState();
}

class _ChatNotificationHostState extends ConsumerState<ChatNotificationHost> {
  late final AppLifecycleListener _lifecycle;
  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        ref.invalidate(chatUnreadCountsProvider);
        ref.invalidate(chatConversationsProvider);
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(chatInboxProvider, (previous, next) {
      final message = next.asData?.value;
      if (message == null ||
          previous?.asData?.value?.id == message.id ||
          ref.read(visibleChatProvider) == message.conversationId ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        return;
      }
      widget.messengerKey.currentState
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('You have a new message'),
            duration: Duration(seconds: 4),
          ),
        );
    });
    return widget.child;
  }
}
