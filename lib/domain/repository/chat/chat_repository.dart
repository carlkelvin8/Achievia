import 'dart:async';

import 'package:achievia/domain/entities/api/chat/chat_conversation_entity.dart';
import 'package:achievia/domain/entities/api/chat/chat_message_entity.dart';
import 'package:achievia/domain/entities/api/chat/chat_person_entity.dart';
import 'package:achievia/domain/entities/api/chat/chat_report_reason.dart';
import 'package:achievia/domain/entities/api/chat/chat_typing_event_entity.dart';

abstract class ChatRepository {
  Stream<ChatMessageEntity?> subscribeToInbox();
  Future<Map<String, int>> getUnreadCounts();
  Future<void> markRead(String conversationId, String messageId);
  Future<List<ChatConversationEntity>> getConversations();
  Future<List<ChatMessageEntity>> getMessages(String conversationId);
  Future<List<ChatPersonEntity>> searchPeople(String query);
  Future<List<ChatPersonEntity>> listPeople({int limit = 50, int offset = 0});
  Future<ChatConversationEntity> startDirectConversation(String profileId);
  Future<ChatMessageEntity> sendMessage(
    String conversationId,
    String body, {
    String? messageId,
  });
  Stream<ChatMessageEntity> subscribeToMessages(
    String conversationId, {
    void Function()? onSynchronize,
  });
  Future<void> sendTypingIndicator(String conversationId, bool isTyping);
  Stream<ChatTypingEventEntity> subscribeToTypingIndicators(
    String conversationId,
  );
  Future<bool> isOtherPersonBlocked(String conversationId);
  Future<void> setOtherPersonBlocked(String conversationId, bool blocked);
  Future<void> reportChat(
    String conversationId,
    ChatReportReason reason, {
    String? details,
    String? messageId,
  });
}
