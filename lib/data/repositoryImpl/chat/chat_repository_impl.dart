import 'dart:async';

import 'package:achievia/data/data_source/chat/chat_remote_datasource.dart';
import 'package:achievia/domain/entities/api/chat/chat_conversation_entity.dart';
import 'package:achievia/domain/entities/api/chat/chat_message_entity.dart';
import 'package:achievia/domain/entities/api/chat/chat_person_entity.dart';
import 'package:achievia/domain/entities/api/chat/chat_report_reason.dart';
import 'package:achievia/domain/entities/api/chat/chat_typing_event_entity.dart';
import 'package:achievia/domain/repository/chat/chat_repository.dart';
import 'package:injectable/injectable.dart';

@lazySingleton
@injectable
class ChatRepositoryImpl implements ChatRepository {
  final ChatDataSource datasource;

  ChatRepositoryImpl(this.datasource);

  @override
  Stream<ChatMessageEntity?> subscribeToInbox() =>
      datasource.subscribeToInbox().map((dto) => dto?.toEntity());
  @override
  Future<Map<String, int>> getUnreadCounts() => datasource.getUnreadCounts();
  @override
  Future<void> markRead(String conversationId, String messageId) =>
      datasource.markRead(conversationId, messageId);

  @override
  Future<List<ChatConversationEntity>> getConversations() async {
    final dtos = await datasource.getConversations();
    return dtos.map((dto) => dto.toEntity()).toList();
  }

  @override
  Future<List<ChatMessageEntity>> getMessages(String conversationId) async {
    final dtos = await datasource.getMessages(conversationId);
    return dtos.map((dto) => dto.toEntity()).toList();
  }

  @override
  Future<List<ChatPersonEntity>> searchPeople(String query) async {
    final dtos = await datasource.searchPeople(query);
    return dtos.map((dto) => dto.toEntity()).toList();
  }

  @override
  Future<List<ChatPersonEntity>> listPeople({
    int limit = 50,
    int offset = 0,
  }) async {
    final dtos = await datasource.listPeople(limit: limit, offset: offset);
    return dtos.map((dto) => dto.toEntity()).toList();
  }

  @override
  Future<ChatConversationEntity> startDirectConversation(
    String profileId,
  ) async {
    final dto = await datasource.startDirectConversation(profileId);
    return dto.toEntity();
  }

  @override
  Future<ChatMessageEntity> sendMessage(
    String conversationId,
    String body, {
    String? messageId,
  }) async {
    final dto = await datasource.sendMessage(
      conversationId,
      body,
      messageId: messageId,
    );
    return dto.toEntity();
  }

  @override
  Stream<ChatMessageEntity> subscribeToMessages(
    String conversationId, {
    void Function()? onSynchronize,
  }) {
    return datasource
        .subscribeToMessages(conversationId, onSynchronize: onSynchronize)
        .map((dto) => dto.toEntity());
  }

  @override
  Future<void> sendTypingIndicator(String conversationId, bool isTyping) async {
    await datasource.sendTypingIndicator(conversationId, isTyping);
  }

  @override
  Stream<ChatTypingEventEntity> subscribeToTypingIndicators(
    String conversationId,
  ) {
    return datasource.subscribeToTypingIndicators(conversationId);
  }

  @override
  Future<bool> isOtherPersonBlocked(String conversationId) {
    return datasource.isOtherPersonBlocked(conversationId);
  }

  @override
  Future<void> setOtherPersonBlocked(String conversationId, bool blocked) {
    return datasource.setOtherPersonBlocked(conversationId, blocked);
  }

  @override
  Future<void> reportChat(
    String conversationId,
    ChatReportReason reason, {
    String? details,
    String? messageId,
  }) {
    return datasource.reportChat(
      conversationId,
      reason,
      details: details,
      messageId: messageId,
    );
  }
}
