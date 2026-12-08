import 'dart:async';

import 'package:achievia/domain/entities/api/chat/chat_conversation_entity.dart';
import 'package:achievia/domain/entities/api/chat/chat_message_entity.dart';
import 'package:achievia/domain/entities/api/chat/chat_typing_event_entity.dart';
import 'package:achievia/domain/use_cases/chat/chat_use_case.dart';
import 'package:achievia/presentation/provider/auth/account_scope.dart';
import 'package:achievia/presentation/provider/chat/chat_inbox_provider.dart';
import 'package:achievia/presentation/provider/chat/chat_provider.dart';
import 'package:achievia/presentation/screens/main/chat_thread_screen.dart';
import 'package:achievia/presentation/widgets/chat/chat_notification_host.dart';
import 'package:achievia/presentation/widgets/list_items/message_list_item.dart';
import 'package:achievia/presentation/widgets/navigation/bottom_nav_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

final conversation = ChatConversationEntity(
  id: 'c1',
  type: ChatConversationType.direct,
  title: 'Partner',
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);
ChatMessageEntity message(int n) => ChatMessageEntity(
  id: 'm$n',
  conversationId: 'c1',
  senderId: 'other',
  body: 'saved message $n',
  createdAt: DateTime.utc(2026, 1, 1, 0, n),
);

class _ChatFake implements ChatUseCase {
  Future<List<ChatMessageEntity>> Function() fetch = () async => [];
  Future<List<ChatMessageEntity>> Function(String)? fetchFor;
  Future<void> Function(String, String)? mark;
  final events = StreamController<ChatMessageEntity>.broadcast();
  final inbox = StreamController<ChatMessageEntity?>.broadcast();
  final reads = <String>[];
  @override
  Future<List<ChatMessageEntity>> getMessages(String id) =>
      fetchFor?.call(id) ?? fetch();
  @override
  Future<List<ChatConversationEntity>> getConversations() async => [
    conversation,
  ];
  @override
  Future<Map<String, int>> getUnreadCounts() async => {};
  @override
  Future<void> markRead(String id, String messageId) async {
    reads.add(messageId);
    await mark?.call(id, messageId);
  }

  @override
  Future<bool> isOtherPersonBlocked(String id) async => false;
  @override
  Stream<ChatMessageEntity> subscribeToMessages(
    String id, {
    void Function()? onSynchronize,
  }) => events.stream;
  @override
  Stream<ChatMessageEntity?> subscribeToInbox() => inbox.stream;
  @override
  Stream<ChatTypingEventEntity> subscribeToTypingIndicators(String id) =>
      const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

void main() {
  late _ChatFake fake;
  late ProviderContainer container;
  setUp(() {
    fake = _ChatFake();
    container = ProviderContainer(
      overrides: [
        chatUseCaseProvider.overrideWithValue(fake),
        activeAccountIdProvider.overrideWith((ref) => Stream.value('me')),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await fake.events.close();
    await fake.inbox.close();
  });
  Widget app(Widget child, {GlobalKey<NavigatorState>? navigatorKey}) =>
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(navigatorKey: navigatorKey, home: child),
      );

  testWidgets('switching a mounted chat rejects an old pending read receipt', (
    tester,
  ) async {
    final pending = Completer<void>();
    final second = ChatConversationEntity(
      id: 'c2',
      type: ChatConversationType.direct,
      title: 'Second partner',
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
    fake.fetchFor = (id) async => [
      ChatMessageEntity(
        id: id == 'c1' ? 'm1' : 'm2',
        conversationId: id,
        senderId: 'other',
        body: 'history $id',
        createdAt: DateTime.utc(2026),
      ),
    ];
    fake.mark = (id, _) => id == 'c1' ? pending.future : Future.value();
    await tester.pumpWidget(app(ChatThreadScreen(conversation: conversation)));
    await tester.pumpAndSettle();
    expect(fake.reads, ['m1']);
    await tester.pumpWidget(app(ChatThreadScreen(conversation: second)));
    await tester.pumpAndSettle();
    expect(find.text('history c2'), findsOneWidget);
    expect(find.text('history c1'), findsNothing);
    expect(fake.reads, ['m1', 'm2']);
    pending.completeError(Exception('old receipt connection failed'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 11));
    expect(fake.reads, ['m1', 'm2']);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets(
    'failed read receipt retries without falsely clearing its boundary',
    (tester) async {
      fake.fetch = () async => [message(1)];
      var attempts = 0;
      fake.mark = (_, _) async {
        if (++attempts == 1) throw Exception('offline');
      };
      await tester.pumpWidget(
        app(ChatThreadScreen(conversation: conversation)),
      );
      await tester.pumpAndSettle();
      expect(fake.reads, ['m1']);
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      expect(fake.reads, ['m1', 'm1']);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );

  testWidgets('incoming messages stay unread while viewing older history', (
    tester,
  ) async {
    fake.fetch = () async => List.generate(50, (i) => message(i + 1));
    await tester.pumpWidget(app(ChatThreadScreen(conversation: conversation)));
    await tester.pumpAndSettle();
    expect(fake.reads, ['m50']);
    final list = find.byType(ListView);
    await tester.drag(list, const Offset(0, 500));
    await tester.pumpAndSettle();
    fake.events.add(message(51));
    await tester.pumpAndSettle();
    expect(fake.reads, ['m50']);
    final scroll = tester.state<ScrollableState>(
      find.descendant(of: list, matching: find.byType(Scrollable)),
    );
    scroll.position.jumpTo(0);
    await tester.pumpAndSettle();
    expect(fake.reads, ['m50', 'm51']);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets(
    'loading becomes saved history and sends a receipt only after rendering',
    (tester) async {
      final pending = Completer<List<ChatMessageEntity>>();
      fake.fetch = () => pending.future;
      await tester.pumpWidget(
        app(ChatThreadScreen(conversation: conversation)),
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('No messages yet'), findsNothing);
      expect(fake.reads, isEmpty);
      pending.complete([message(1), message(2)]);
      await tester.pumpAndSettle();
      expect(find.text('saved message 1'), findsOneWidget);
      expect(find.text('saved message 2'), findsOneWidget);
      expect(fake.reads, ['m2']);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );

  testWidgets(
    'failed history never says empty; retry can establish a genuinely empty chat',
    (tester) async {
      fake.fetch = () async => throw Exception('offline');
      await tester.pumpWidget(
        app(ChatThreadScreen(conversation: conversation)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('No messages yet'), findsNothing);
      fake.fetch = () async => [];
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('No messages yet'), findsOneWidget);
      expect(fake.reads, isEmpty);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );

  testWidgets(
    'covered chat does not read new messages until the user returns',
    (tester) async {
      fake.fetch = () async => [message(1)];
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        app(
          ChatThreadScreen(conversation: conversation),
          navigatorKey: navigator,
        ),
      );
      await tester.pumpAndSettle();
      expect(fake.reads, ['m1']);
      unawaited(
        navigator.currentState!.push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Other page')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      fake.events.add(message(2));
      await tester.pumpAndSettle();
      expect(fake.reads, ['m1']);
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      expect(fake.reads, ['m1', 'm2']);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );

  testWidgets(
    'unread navigation counter and conversation highlight clear together',
    (tester) async {
      var counts = <String, int>{'c1': 3};
      // The UI consumes the exact same count source in navigation and rows.
      final uiContainer = ProviderContainer(
        overrides: [
          chatUnreadCountsProvider.overrideWith((ref) async => counts),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: uiContainer,
          child: MaterialApp(
            home: Scaffold(
              body: MessageListItem(conversations: [conversation]),
              bottomNavigationBar: Consumer(
                builder: (context, ref, _) => AppBottomNavBar(
                  currentIndex: 2,
                  unreadMessageCount: ref.watch(chatUnreadTotalProvider),
                  onTap: (_) {},
                ),
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.text('3'), findsNWidgets(2));
      // A missing denormalized preview is not proof of an empty history.
      expect(find.text('No messages yet'), findsNothing);
      expect(find.text('Open conversation'), findsOneWidget);
      expect(
        tester.widget<ListTile>(find.byType(ListTile)).tileColor,
        isNotNull,
      );
      counts = {};
      uiContainer.invalidate(chatUnreadCountsProvider);
      await tester.pumpAndSettle();
      expect(find.text('3'), findsNothing);
      expect(tester.widget<ListTile>(find.byType(ListTile)).tileColor, isNull);
      await tester.pumpWidget(const SizedBox());
      uiContainer.dispose();
    },
  );

  testWidgets(
    'other pages receive one notice, own messages and active chat are suppressed',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final messenger = GlobalKey<ScaffoldMessengerState>();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            scaffoldMessengerKey: messenger,
            builder: (_, child) =>
                ChatNotificationHost(messengerKey: messenger, child: child!),
            home: const Scaffold(body: Text('Other page')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      fake.inbox.add(message(1));
      fake.inbox.add(message(1));
      await tester.pumpAndSettle();
      expect(find.text('You have a new message'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      fake.inbox.add(message(1));
      container.read(visibleChatProvider.notifier).setVisible('c1');
      fake.inbox.add(message(2));
      await tester.pumpAndSettle();
      expect(find.text('You have a new message'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );
}
