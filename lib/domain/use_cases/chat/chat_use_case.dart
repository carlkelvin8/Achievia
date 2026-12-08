import 'dart:async';

import 'package:achievia/data/repositoryImpl/chat/chat_repository_impl.dart';
import 'package:achievia/domain/entities/api/chat/chat_conversation_entity.dart';
import 'package:achievia/domain/entities/api/chat/chat_message_entity.dart';
import 'package:achievia/domain/entities/api/chat/chat_person_entity.dart';
import 'package:achievia/domain/entities/api/chat/chat_report_reason.dart';
import 'package:achievia/domain/entities/api/chat/chat_typing_event_entity.dart';
import 'package:injectable/injectable.dart';

@injectable
class ChatUseCase {
  final ChatRepositoryImpl repository;

  ChatUseCase(this.repository);

  Stream<ChatMessageEntity?> subscribeToInbox() =>
      repository.subscribeToInbox();
  Future<Map<String, int>> getUnreadCounts() => repository.getUnreadCounts();
  Future<void> markRead(String conversationId, String messageId) =>
      repository.markRead(conversationId, messageId);

  Future<List<ChatConversationEntity>> getConversations() async {
    return await repository.getConversations();
  }

  Future<List<ChatMessageEntity>> getMessages(String conversationId) async {
    return await repository.getMessages(conversationId);
  }

  Future<List<ChatPersonEntity>> searchPeople(String query) async {
    return await repository.searchPeople(query);
  }

  Future<List<ChatPersonEntity>> listPeople({
    int limit = 50,
    int offset = 0,
  }) async {
    return await repository.listPeople(limit: limit, offset: offset);
  }

  Future<ChatConversationEntity> startDirectConversation(
    String profileId,
  ) async {
    return await repository.startDirectConversation(profileId);
  }

  Future<ChatMessageEntity> sendMessage(
    String conversationId,
    String body, {
    String? messageId,
  }) async {
    return await repository.sendMessage(
      conversationId,
      body,
      messageId: messageId,
    );
  }

  Stream<ChatMessageEntity> subscribeToMessages(
    String conversationId, {
    void Function()? onSynchronize,
  }) {
    return repository.subscribeToMessages(
      conversationId,
      onSynchronize: onSynchronize,
    );
  }

  Future<void> sendTypingIndicator(String conversationId, bool isTyping) async {
    await repository.sendTypingIndicator(conversationId, isTyping);
  }

  Stream<ChatTypingEventEntity> subscribeToTypingIndicators(
    String conversationId,
  ) {
    return repository.subscribeToTypingIndicators(conversationId);
  }

  Future<bool> isOtherPersonBlocked(String conversationId) async {
    return await repository.isOtherPersonBlocked(conversationId);
  }

  Future<void> setOtherPersonBlocked(
    String conversationId,
    bool blocked,
  ) async {
    await repository.setOtherPersonBlocked(conversationId, blocked);
  }

  Future<void> reportChat(
    String conversationId,
    ChatReportReason reason, {
    String? details,
    String? messageId,
  }) async {
    await repository.reportChat(
      conversationId,
      reason,
      details: details,
      messageId: messageId,
    );
  }
}
