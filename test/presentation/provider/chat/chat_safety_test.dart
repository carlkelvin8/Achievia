import 'package:achievia/domain/entities/api/chat/chat_conversation_entity.dart';
import 'package:achievia/domain/entities/api/chat/chat_message_entity.dart';
import 'package:achievia/domain/entities/api/chat/chat_report_reason.dart';
import 'package:achievia/domain/entities/api/chat/chat_typing_event_entity.dart';
import 'package:achievia/domain/use_cases/chat/chat_use_case.dart';
import 'package:achievia/presentation/provider/chat/chat_provider.dart';
import 'package:achievia/presentation/widgets/chat/chat_report_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeChatUseCase implements ChatUseCase {
  bool blocked = false;
  Object? blockStateError;
  Object? changeError;
  Object? sendError;
  final reports = <Map<String, Object?>>[];

  @override
  Future<List<ChatMessageEntity>> getMessages(String conversationId) async =>
      const [];

  @override
  Stream<ChatMessageEntity> subscribeToMessages(
    String conversationId, {
    void Function()? onSynchronize,
  }) => const Stream.empty();

  @override
  Stream<ChatTypingEventEntity> subscribeToTypingIndicators(
    String conversationId,
  ) => const Stream.empty();

  @override
  Future<void> sendTypingIndicator(
    String conversationId,
    bool isTyping,
  ) async {}

  @override
  Future<bool> isOtherPersonBlocked(String conversationId) async {
    final error = blockStateError;
    if (error != null) throw error;
    return blocked;
  }

  @override
  Future<void> setOtherPersonBlocked(String conversationId, bool value) async {
    final error = changeError;
    if (error != null) throw error;
    blocked = value;
  }

  @override
  Future<void> reportChat(
    String conversationId,
    ChatReportReason reason, {
    String? details,
    String? messageId,
  }) async {
    final error = changeError;
    if (error != null) throw error;
    reports.add({
      'conversation': conversationId,
      'reason': reason,
      'details': details,
      'message': messageId,
    });
  }

  @override
  Future<ChatMessageEntity> sendMessage(
    String conversationId,
    String body, {
    String? messageId,
  }) async {
    throw sendError!;
  }

  @override
  Future<List<ChatConversationEntity>> getConversations() async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

void main() {
  late _FakeChatUseCase fake;
  late ProviderContainer container;
  final provider = chatThreadProvider('c1');

  Future<void> start() async {
    fake = _FakeChatUseCase();
  }

  Future<void> listen() async {
    container = ProviderContainer(
      overrides: [chatUseCaseProvider.overrideWithValue(fake)],
    );
    addTearDown(container.dispose);
    final subscription = container.listen(provider, (_, _) {});
    addTearDown(subscription.close);
    await Future<void>.delayed(Duration.zero);
  }

  setUp(start);

  test('the saved block state is loaded with the chat', () async {
    fake.blocked = true;
    await listen();
    expect(container.read(provider).isBlockedByMe, isTrue);
  });

  test('a failed block check leaves the chat usable', () async {
    fake.blockStateError = Exception('function does not exist');
    await listen();
    final state = container.read(provider);
    expect(state.isBlockedByMe, isFalse);
    expect(state.errorMessage, isNull);
  });

  test(
    'blocking and unblocking change the state and clear the draft',
    () async {
      await listen();
      final notifier = container.read(provider.notifier);
      notifier.composerController.text = 'draft';

      expect(await notifier.setBlocked(true), isTrue);
      expect(fake.blocked, isTrue);
      expect(container.read(provider).isBlockedByMe, isTrue);
      expect(notifier.composerController.text, isEmpty);

      expect(await notifier.setBlocked(false), isTrue);
      expect(container.read(provider).isBlockedByMe, isFalse);
      notifier.composerController.clear();
    },
  );

  test('a failed block keeps the old state and shows an error', () async {
    await listen();
    fake.changeError = Exception('offline');
    final notifier = container.read(provider.notifier);

    expect(await notifier.setBlocked(true), isFalse);
    final state = container.read(provider);
    expect(state.isBlockedByMe, isFalse);
    expect(state.errorMessage, isNotNull);
  });

  test('a report carries the reason, details and message', () async {
    await listen();
    final notifier = container.read(provider.notifier);

    final sent = await notifier.report(
      ChatReportReason.spam,
      details: 'selling answers',
      messageId: 'm1',
    );

    expect(sent, isTrue);
    expect(fake.reports.single, {
      'conversation': 'c1',
      'reason': ChatReportReason.spam,
      'details': 'selling answers',
      'message': 'm1',
    });
  });

  test('a message refused by a block does not say who blocked whom', () async {
    await listen();
    fake.sendError = Exception('PostgrestException(message: chat_blocked)');
    final notifier = container.read(provider.notifier);
    notifier.composerController.text = 'hello';

    await notifier.send();

    final state = container.read(provider);
    expect(state.errorMessage, chatBlockedMessage);
    expect(state.isSending, isFalse);
    expect(notifier.composerController.text, 'hello');
    notifier.composerController.clear();
  });

  test('report reasons match the codes the database accepts', () {
    expect(ChatReportReason.values.map((r) => r.code), [
      'harassment',
      'hate',
      'sexual',
      'spam',
      'other',
    ]);
  });

  testWidgets('the report dialog needs a reason and trims the details', (
    tester,
  ) async {
    ChatReportDraft? draft;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              draft = await showChatReportDialog(context, title: 'Report');
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    const submit = ValueKey('chat-report-submit');
    expect(tester.widget<TextButton>(find.byKey(submit)).onPressed, isNull);

    await tester.tap(find.byKey(const ValueKey('chat-report-harassment')));
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('chat-report-details')),
      '  rude messages  ',
    );
    await tester.pump();
    await tester.tap(find.byKey(submit));
    await tester.pumpAndSettle();

    expect(draft?.reason, ChatReportReason.harassment);
    expect(draft?.details, 'rude messages');
  });
}
