import 'dart:async';
import 'dart:collection';

import 'package:achievia/domain/entities/api/chat/chat_message_entity.dart';
import 'package:achievia/presentation/provider/auth/account_scope.dart';
import 'package:achievia/presentation/provider/chat/chat_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Account-scoped and kept alive by MyApp, including outside the Messages tab.
/// Null events mean reconnect/read-state/membership reconciliation, not a toast.
final chatInboxProvider = StreamProvider<ChatMessageEntity?>((ref) {
  final accountId = ref.watch(
    activeAccountIdProvider.select((value) => value.value),
  );
  if (accountId == null) return const Stream.empty();
  final controller = StreamController<ChatMessageEntity?>();
  final seen = <String>{};
  Timer? debounce;
  var disposed = false;
  void refresh() {
    // Coalesce a burst without postponing the refresh on every new message.
    if (disposed || debounce?.isActive == true) return;
    debounce = Timer(const Duration(milliseconds: 80), () {
      if (disposed) return;
      ref.invalidate(chatConversationsProvider);
      ref.invalidate(chatUnreadCountsProvider);
    });
  }

  final subscription = ref
      .read(chatUseCaseProvider)
      .subscribeToInbox()
      .listen(
        (message) {
          refresh();
          if (message == null ||
              message.senderId == accountId ||
              !seen.add(message.id)) {
            return;
          }
          // Bound event deduplication memory; unread totals always come from SQL.
          if (seen.length > 1000) seen.remove(seen.first);
          controller.add(message);
        },
        onError: (Object error, StackTrace stack) {
          refresh();
          controller.addError(error, stack);
        },
      );
  ref.onDispose(() {
    disposed = true;
    debounce?.cancel();
    unawaited(subscription.cancel());
    unawaited(controller.close());
  });
  return controller.stream;
});

final chatUnreadCountsProvider = FutureProvider<Map<String, int>>((ref) async {
  final accountId = ref.watch(
    activeAccountIdProvider.select((value) => value.value),
  );
  if (accountId == null) {
    return const {};
  }
  return _AccountUnreadCounts(
    accountId,
    await ref.read(chatUseCaseProvider).getUnreadCounts(),
  );
});

class _AccountUnreadCounts extends UnmodifiableMapView<String, int> {
  final String accountId;
  _AccountUnreadCounts(this.accountId, super.map);
}

// Preserve confirmed counts on a transient failure, but never carry another
// account's previous AsyncValue through a sign-out/switch/reload.
final chatDisplayedUnreadCountsProvider = Provider<Map<String, int>>((ref) {
  final counts =
      ref.watch(chatUnreadCountsProvider).value ?? const <String, int>{};
  if (counts is _AccountUnreadCounts &&
      counts.accountId !=
          ref.watch(activeAccountIdProvider.select((value) => value.value))) {
    return const {};
  }
  return counts;
});

final chatUnreadTotalProvider = Provider<int>((ref) {
  final counts = ref.watch(chatDisplayedUnreadCountsProvider);
  return counts.values.fold(0, (total, count) => total + count);
});

final visibleChatProvider = NotifierProvider<VisibleChatNotifier, String?>(
  VisibleChatNotifier.new,
);

class VisibleChatNotifier extends Notifier<String?> {
  @override
  String? build() {
    ref.watch(activeAccountIdProvider.select((value) => value.value));
    return null;
  }

  void setVisible(String? id) => state = id;
  void clear(String id) {
    if (ref.mounted && state == id) state = null;
  }
}
