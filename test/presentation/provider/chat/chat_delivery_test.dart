import 'dart:async';

import 'package:achievia/domain/entities/api/chat/chat_conversation_entity.dart';
import 'package:achievia/domain/entities/api/chat/chat_message_entity.dart';
import 'package:achievia/domain/entities/api/chat/chat_typing_event_entity.dart';
import 'package:achievia/domain/use_cases/chat/chat_use_case.dart';
import 'package:achievia/presentation/provider/auth/account_scope.dart';
import 'package:achievia/presentation/provider/chat/chat_inbox_provider.dart';
import 'package:achievia/presentation/provider/chat/chat_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

ChatMessageEntity msg(
  String id, {
  String conversation = 'c1',
  String sender = 'other',
}) => ChatMessageEntity(
  id: id,
  conversationId: conversation,
  senderId: sender,
  body: id,
  createdAt: DateTime.utc(2026, 11, 7, 0, 0, int.parse(id.substring(1))),
);

class DeliveryFake implements ChatUseCase {
  final inbox = StreamController<ChatMessageEntity?>.broadcast();
  final streams = <String, StreamController<ChatMessageEntity>>{};
  final joins = <String, void Function()?>{};
  final history = <String, List<ChatMessageEntity>>{};
  Future<List<ChatMessageEntity>> Function(String)? fetch;
  Future<ChatMessageEntity> Function(String, String)? send;
  Map<String, int> unread = {};
  Future<Map<String, int>> Function()? unreadFetch;
  int unreadRequests = 0;
  int subscriptions = 0;
  final sentIds = <String?>[];

  @override
  Future<List<ChatMessageEntity>> getMessages(String id) =>
      fetch?.call(id) ?? Future.value(history[id] ?? []);
  @override
  Stream<ChatMessageEntity> subscribeToMessages(
    String id, {
    void Function()? onSynchronize,
  }) {
    joins[id] = onSynchronize;
    return (streams[id] ??= StreamController.broadcast()).stream;
  }

  @override
  Stream<ChatMessageEntity?> subscribeToInbox() {
    subscriptions++;
    return inbox.stream;
  }

  @override
  Future<Map<String, int>> getUnreadCounts() async {
    unreadRequests++;
    if (unreadFetch != null) return unreadFetch!();
    return {...unread};
  }

  @override
  Future<List<ChatConversationEntity>> getConversations() async => [];
  @override
  Future<bool> isOtherPersonBlocked(String id) async => false;
  @override
  Stream<ChatTypingEventEntity> subscribeToTypingIndicators(String id) =>
      const Stream.empty();
  @override
  Future<void> sendTypingIndicator(String id, bool typing) async {}
  @override
  Future<ChatMessageEntity> sendMessage(
    String id,
    String body, {
    String? messageId,
  }) {
    sentIds.add(messageId);
    return send!(id, body);
  }

  Future<void> close() async {
    await inbox.close();
    for (final stream in streams.values) {
      await stream.close();
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

void main() {
  late DeliveryFake fake;
  late ProviderContainer container;
  setUp(() {
    fake = DeliveryFake();
    container = ProviderContainer(
      overrides: [
        chatUseCaseProvider.overrideWithValue(fake),
        activeAccountIdProvider.overrideWith((ref) => Stream.value('me')),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await fake.close();
  });

  void open(String id) {
    container.listen(chatThreadProvider(id), (_, _) {});
  }

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test(
    'unread refresh never carries previous account counts across a switch',
    () async {
      final accounts = StreamController<String?>();
      final scoped = ProviderContainer(
        overrides: [
          chatUseCaseProvider.overrideWithValue(fake),
          activeAccountIdProvider.overrideWith((ref) => accounts.stream),
        ],
      );
      scoped.listen(chatUnreadTotalProvider, (_, _) {});
      accounts.add('A');
      fake.unread = {'c1': 4};
      await scoped.read(activeAccountIdProvider.future);
      await scoped.read(chatUnreadCountsProvider.future);
      expect(scoped.read(chatUnreadTotalProvider), 4);
      final pending = Completer<Map<String, int>>();
      fake.unreadFetch = () => pending.future;
      accounts.add('B');
      await settle();
      expect(scoped.read(chatUnreadTotalProvider), 0);
      pending.completeError(Exception('offline on account B'));
      await settle();
      expect(scoped.read(chatUnreadTotalProvider), 0);
      scoped.dispose();
      await accounts.close();
    },
  );

  test(
    'synchronization during a pending history fetch queues one catch-up',
    () async {
      final pending = Completer<List<ChatMessageEntity>>();
      var requests = 0;
      fake.fetch = (_) => ++requests == 1
          ? pending.future
          : Future.value([msg('m1'), msg('m2')]);
      open('c1');
      await settle();
      fake.joins['c1']!();
      fake.joins['c1']!();
      expect(requests, 1);
      pending.complete([msg('m1')]);
      await settle();
      expect(requests, 2);
      expect(
        container.read(chatThreadProvider('c1')).messages.map((m) => m.id),
        ['m1', 'm2'],
      );
    },
  );

  test(
    'rapid simultaneous events stay ordered and subscriptions leave on disposal',
    () async {
      final sub = container.listen(chatThreadProvider('c1'), (_, _) {});
      await settle();
      for (var i = 40; i > 0; i--) {
        fake.streams['c1']!.add(msg('m$i', sender: i.isEven ? 'me' : 'other'));
        fake.streams['c1']!.add(msg('m$i'));
      }
      await settle();
      expect(
        container.read(chatThreadProvider('c1')).messages.map((m) => m.id),
        [for (var i = 1; i <= 40; i++) 'm$i'],
      );
      sub.close();
      await container.pump();
      await settle();
      expect(fake.streams['c1']!.hasListener, isFalse);
    },
  );

  testWidgets('continuous inbox traffic cannot starve unread reconciliation', (
    tester,
  ) async {
    container.listen(activeAccountIdProvider, (_, _) {});
    await tester.pump();
    container.listen(chatInboxProvider, (_, _) {});
    container.listen(chatUnreadTotalProvider, (_, _) {});
    await tester.pump();
    final initialRequests = fake.unreadRequests;
    for (var i = 1; i <= 10; i++) {
      fake.unread = {'c1': i};
      fake.inbox.add(msg('m$i'));
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(fake.unreadRequests, greaterThan(initialRequests));
    await tester.pump(const Duration(milliseconds: 100));
    expect(container.read(chatUnreadTotalProvider), 10);
  });

  test(
    'unread totals retain the last confirmed value during a refresh',
    () async {
      final pending = Completer<Map<String, int>>();
      var requests = 0;
      final scoped = ProviderContainer(
        overrides: [
          chatUnreadCountsProvider.overrideWith(
            (ref) => ++requests == 1 ? Future.value({'c1': 4}) : pending.future,
          ),
        ],
      );
      addTearDown(scoped.dispose);
      scoped.listen(chatUnreadTotalProvider, (_, _) {});
      await settle();
      expect(scoped.read(chatUnreadTotalProvider), 4);
      scoped.invalidate(chatUnreadCountsProvider);
      await settle();
      expect(scoped.read(chatUnreadTotalProvider), 4);
      pending.completeError(Exception('offline'));
      await settle();
      expect(scoped.read(chatUnreadTotalProvider), 4);
    },
  );

  test(
    'incoming message during initial fetch survives history completion once',
    () async {
      final pending = Completer<List<ChatMessageEntity>>();
      fake.fetch = (_) => pending.future;
      open('c1');
      await settle();
      expect(container.read(chatThreadProvider('c1')).isLoading, isTrue);
      fake.streams['c1']!.add(msg('m2'));
      await settle();
      pending.complete([msg('m1'), msg('m2')]);
      await settle();
      final state = container.read(chatThreadProvider('c1'));
      expect(state.messages.map((m) => m.id), ['m1', 'm2']);
      expect(state.hasLoadedHistory, isTrue);
      expect(state.isLoading, isFalse);
    },
  );

  test(
    'late old refresh cannot overwrite a newer success or its loading state',
    () async {
      final first = Completer<List<ChatMessageEntity>>();
      fake.fetch = (_) => first.future;
      open('c1');
      await settle();
      fake.fetch = (_) async => [msg('m2')];
      await container.read(chatThreadProvider('c1').notifier).load();
      first.completeError(Exception('old offline error'));
      await settle();
      final state = container.read(chatThreadProvider('c1'));
      expect(state.errorMessage, isNull);
      expect(state.messages.single.id, 'm2');
    },
  );

  test(
    'switching conversations isolates delayed responses and ignores wrong events',
    () async {
      final pending = Completer<List<ChatMessageEntity>>();
      fake.fetch = (id) => id == 'c1'
          ? pending.future
          : Future.value([msg('m2', conversation: 'c2')]);
      open('c1');
      open('c2');
      await settle();
      fake.streams['c2']!.add(msg('m3')); // wrong conversation
      pending.complete([msg('m1')]);
      await settle();
      expect(container.read(chatThreadProvider('c1')).messages.single.id, 'm1');
      expect(container.read(chatThreadProvider('c2')).messages.single.id, 'm2');
    },
  );

  test(
    'successful empty history is distinct from loading failure and retry',
    () async {
      fake.fetch = (_) async => throw Exception('offline');
      open('c1');
      await settle();
      var state = container.read(chatThreadProvider('c1'));
      expect(state.hasLoadedHistory, isFalse);
      expect(state.errorMessage, isNotNull);
      fake.fetch = (_) async => [];
      fake.joins['c1']!();
      await settle();
      state = container.read(chatThreadProvider('c1'));
      expect(state.hasLoadedHistory, isTrue);
      expect(state.messages, isEmpty);
      expect(state.errorMessage, isNull);
    },
  );

  test(
    'reconnect loads missed messages without duplicating existing events',
    () async {
      fake.history['c1'] = [msg('m1')];
      open('c1');
      await settle();
      fake.history['c1'] = [msg('m1'), msg('m2')];
      fake.joins['c1']!();
      await settle();
      fake.streams['c1']!.add(msg('m2'));
      await settle();
      expect(
        container.read(chatThreadProvider('c1')).messages.map((m) => m.id),
        ['m1', 'm2'],
      );
    },
  );

  test(
    'HTTP send response and realtime echo produce one message; double send is guarded',
    () async {
      open('c1');
      await settle();
      final sent = Completer<ChatMessageEntity>();
      var calls = 0;
      fake.send = (_, _) {
        calls++;
        return sent.future;
      };
      final notifier = container.read(chatThreadProvider('c1').notifier);
      notifier.composerController.text = 'hello';
      final sending = notifier.send();
      await settle();
      await notifier.send();
      fake.streams['c1']!.add(msg('m1', sender: 'me'));
      await settle();
      sent.complete(msg('m1', sender: 'me'));
      await sending;
      expect(calls, 1);
      expect(container.read(chatThreadProvider('c1')).messages, hasLength(1));
    },
  );

  test(
    'retry after an ambiguous network failure reuses one message ID',
    () async {
      open('c1');
      await settle();
      var calls = 0;
      fake.send = (_, _) async {
        if (++calls == 1) {
          fake.streams['c1']!.add(msg('m1', sender: 'me'));
          throw Exception('response lost after commit');
        }
        return msg('m1', sender: 'me');
      };
      final notifier = container.read(chatThreadProvider('c1').notifier);
      notifier.composerController.text = 'hello';
      await notifier.send();
      await settle();
      expect(notifier.composerController.text, 'hello');
      await notifier.send();
      expect(fake.sentIds, hasLength(2));
      expect(fake.sentIds[0], isNotNull);
      expect(fake.sentIds[1], fake.sentIds[0]);
      expect(container.read(chatThreadProvider('c1')).messages, hasLength(1));
    },
  );

  test(
    'reopening uses cached history while fetching and refresh reloads persistence',
    () async {
      fake.history['c1'] = [msg('m1')];
      final sub = container.listen(chatThreadProvider('c1'), (_, _) {});
      await settle();
      sub.close();
      await settle();
      await container.pump();
      final pending = Completer<List<ChatMessageEntity>>();
      fake.fetch = (_) => pending.future;
      open('c1');
      await settle();
      expect(container.read(chatThreadProvider('c1')).messages.single.id, 'm1');
      pending.complete([msg('m1'), msg('m2')]);
      await settle();
      expect(container.read(chatThreadProvider('c1')).messages, hasLength(2));
      // A new container represents a full app refresh: no local history cache.
      final fresh = ProviderContainer(
        overrides: [chatUseCaseProvider.overrideWithValue(fake)],
      );
      addTearDown(fresh.dispose);
      fake.fetch = (_) async => [msg('m1'), msg('m2')];
      fresh.listen(chatThreadProvider('c1'), (_, _) {});
      await settle();
      expect(fresh.read(chatThreadProvider('c1')).messages, hasLength(2));
    },
  );

  test(
    'account cache invalidation rejects the previous generation of responses',
    () async {
      final old = Completer<List<ChatMessageEntity>>();
      fake.fetch = (_) => old.future;
      open('c1');
      await settle();
      fake.fetch = (_) async => [];
      container.invalidate(chatHistoryCacheProvider);
      container.invalidate(chatThreadProvider);
      await container.pump();
      await settle();
      old.complete([msg('m1')]);
      await settle();
      final state = container.read(chatThreadProvider('c1'));
      expect(state.isLoading, isFalse);
      expect(state.hasLoadedHistory, isTrue);
      expect(state.messages, isEmpty);
      expect(container.read(chatHistoryCacheProvider)['c1'], isEmpty);
    },
  );

  test(
    'signing out clears cached chat history through the account reset flow',
    () async {
      final accounts = StreamController<String?>();
      final scoped = ProviderContainer(
        overrides: [
          chatUseCaseProvider.overrideWithValue(fake),
          activeAccountIdProvider.overrideWith((ref) => accounts.stream),
        ],
      );
      scoped.listen(accountCacheResetProvider, (_, _) {});
      accounts.add('me');
      await settle();
      fake.history['c1'] = [msg('m1')];
      scoped.listen(chatThreadProvider('c1'), (_, _) {});
      await settle();
      expect(scoped.read(chatHistoryCacheProvider)['c1'], hasLength(1));
      fake.history['c1'] = [];
      accounts.add(null);
      await settle();
      await scoped.pump();
      await settle();
      expect(scoped.read(chatThreadProvider('c1')).messages, isEmpty);
      expect(scoped.read(chatHistoryCacheProvider)['c1'] ?? [], isEmpty);
      scoped.dispose();
      await accounts.close();
    },
  );

  test(
    'global inbox reconciles unread counts and emits one notification per incoming ID',
    () async {
      container.listen(activeAccountIdProvider, (_, _) {});
      await container.read(activeAccountIdProvider.future);
      final received = <String>[];
      container.listen(chatInboxProvider, (_, next) {
        final message = next.asData?.value;
        if (message != null) received.add(message.id);
      });
      container.listen(chatUnreadTotalProvider, (_, _) {});
      await settle();
      fake.unread = {'c1': 2};
      fake.inbox.add(msg('m1'));
      fake.inbox.add(msg('m1'));
      fake.inbox.add(msg('m2', sender: 'me'));
      await settle();
      await Future<void>.delayed(const Duration(milliseconds: 110));
      await settle();
      expect(received, ['m1']);
      expect(container.read(chatUnreadTotalProvider), 2);
      fake.unread = {'c1': 0};
      fake.inbox.add(null);
      await settle();
      await Future<void>.delayed(const Duration(milliseconds: 110));
      await settle();
      expect(container.read(chatUnreadTotalProvider), 0);
      expect(received, ['m1']);
    },
  );
}
