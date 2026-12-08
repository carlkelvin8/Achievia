import 'dart:async';

import 'package:achievia/data/models/chat/chat_conversation_dto.dart';
import 'package:achievia/data/models/chat/chat_message_dto.dart';
import 'package:achievia/data/models/chat/chat_person_dto.dart';
import 'package:achievia/domain/entities/api/chat/chat_person_entity.dart';
import 'package:achievia/domain/entities/api/chat/chat_report_reason.dart';
import 'package:achievia/domain/entities/api/chat/chat_typing_event_entity.dart';
import 'package:injectable/injectable.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

abstract class ChatDataSource {
  Future<List<ChatConversationDto>> getConversations();
  Stream<ChatMessageDto?> subscribeToInbox();
  Future<Map<String, int>> getUnreadCounts();
  Future<void> markRead(String conversationId, String messageId);
  Future<List<ChatMessageDto>> getMessages(String conversationId);
  Future<List<ChatPersonDto>> searchPeople(String query);
  Future<List<ChatPersonDto>> listPeople({int limit = 50, int offset = 0});
  Future<ChatConversationDto> startDirectConversation(String profileId);
  Future<ChatMessageDto> sendMessage(
    String conversationId,
    String body, {
    String? messageId,
  });
  Stream<ChatMessageDto> subscribeToMessages(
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

@LazySingleton(as: ChatDataSource)
class ChatRemoteDatasource implements ChatDataSource {
  final SupabaseClient? client;
  ChatRemoteDatasource({@ignoreParam this.client});

  SupabaseClient get _supabase => client ?? Supabase.instance.client;

  @override
  Future<List<ChatConversationDto>> getConversations() async {
    final userId = _currentAuthUserId();
    final memberRows = await _supabase
        .from('chat_members')
        .select('conversation_id')
        .eq('profile_id', userId);

    final conversationIds = memberRows
        .map((row) => row['conversation_id'] as String)
        .toList();
    if (conversationIds.isEmpty) return [];

    final conversationRows = await _supabase
        .from('chat_conversations')
        .select(
          'id, type, title, created_by, created_at, updated_at, last_message_at, latest_message',
        )
        .inFilter('id', conversationIds)
        .order('last_message_at', ascending: false, nullsFirst: false);

    final directPeople = await _directConversationPeople(
      currentUserId: userId,
      conversationRows: conversationRows,
    );

    return conversationRows.map((row) {
      final json = Map<String, dynamic>.from(row);
      final person = directPeople[json['id']];
      json['title'] = person?.displayName ?? json['title'];
      json['profile_image'] = person?.profileImage;
      return ChatConversationDto.fromJson(json);
    }).toList();
  }

  /// The other person in each direct conversation (name and picture).
  Future<Map<String, ChatPersonEntity>> _directConversationPeople({
    required String currentUserId,
    required List<dynamic> conversationRows,
  }) async {
    final directConversationIds = conversationRows
        .where((row) => row['type'] == 'direct')
        .where((row) {
          final title = row['title'] as String?;
          return title == null || title.trim().isEmpty;
        })
        .map((row) => row['id'] as String)
        .toList();

    if (directConversationIds.isEmpty) {
      return {};
    }

    final memberRows = await _supabase
        .from('chat_members')
        .select('conversation_id, profile_id')
        .inFilter('conversation_id', directConversationIds);

    final targetProfileByConversation = <String, String>{};
    final targetProfileIds = <String>{};
    for (final row in memberRows) {
      final profileId = row['profile_id'] as String;
      if (profileId == currentUserId) {
        continue;
      }

      final conversationId = row['conversation_id'] as String;
      targetProfileByConversation[conversationId] = profileId;
      targetProfileIds.add(profileId);
    }

    if (targetProfileIds.isEmpty) {
      return {};
    }

    final profileRows = await _supabase.rpc<List<dynamic>>(
      'chat_profile_summaries',
      params: {'profile_ids': targetProfileIds.toList()},
    );

    final peopleById = {
      for (final row in profileRows)
        row['id'] as String: ChatPersonDto.fromJson(
          Map<String, dynamic>.from(row),
        ).toEntity(),
    };

    return {
      for (final entry in targetProfileByConversation.entries)
        if (peopleById[entry.value] != null)
          entry.key: peopleById[entry.value]!,
    };
  }

  @override
  Future<List<ChatMessageDto>> getMessages(String conversationId) async {
    final userId = _currentAuthUserId();
    final membership = await _supabase
        .from('chat_members')
        .select('conversation_id')
        .eq('conversation_id', conversationId)
        .eq('profile_id', userId)
        .maybeSingle();
    if (membership == null) throw StateError('Conversation is not accessible');

    // Keyset pagination avoids the API row cap and offset drift during inserts.
    final messages = <ChatMessageDto>[];
    Map<String, dynamic>? cursor;
    while (true) {
      var query = _supabase
          .from('chat_messages')
          .select('id, conversation_id, sender_id, body, created_at')
          .eq('conversation_id', conversationId);
      if (cursor != null) {
        final time = cursor['created_at'];
        final id = cursor['id'];
        query = query.or(
          'created_at.gt.$time,and(created_at.eq.$time,id.gt.$id)',
        );
      }
      final rows = await query
          .order('created_at', ascending: true)
          .order('id', ascending: true)
          .limit(500);
      if (_currentAuthUserId() != userId) throw StateError('Account changed');
      if (rows.isEmpty) break;
      messages.addAll(rows.map(ChatMessageDto.fromJson));
      cursor = rows.last;
    }
    return messages;
  }

  @override
  Future<List<ChatPersonDto>> searchPeople(String query) async {
    final trimmedQuery = query.trim();
    if (trimmedQuery.length < 2) {
      return [];
    }

    _currentAuthUserId();
    final rows = await _supabase.rpc<List<dynamic>>(
      'search_profiles_for_chat',
      params: {'search_query': trimmedQuery},
    );

    return rows
        .map((row) => ChatPersonDto.fromJson(Map<String, dynamic>.from(row)))
        .toList();
  }

  @override
  Future<List<ChatPersonDto>> listPeople({
    int limit = 50,
    int offset = 0,
  }) async {
    _currentAuthUserId();
    final rows = await _supabase.rpc<List<dynamic>>(
      'list_profiles_for_chat',
      params: {'result_limit': limit, 'result_offset': offset},
    );

    return rows
        .map((row) => ChatPersonDto.fromJson(Map<String, dynamic>.from(row)))
        .toList();
  }

  /// The first object of an RPC result that is either one object or a list.
  static Map<String, dynamic>? _singleRow(Object? result) {
    final value = result is List
        ? (result.isEmpty ? null : result.first)
        : result;
    return value is Map ? Map<String, dynamic>.from(value) : null;
  }

  @override
  Future<ChatConversationDto> startDirectConversation(String profileId) async {
    final trimmedProfileId = profileId.trim();
    if (trimmedProfileId.isEmpty) {
      throw ArgumentError.value(
        profileId,
        'profileId',
        'Profile ID is required',
      );
    }

    _currentAuthUserId();
    // The function is declared as returning one conversation object, but a
    // deployed variant answers with a one-element list. Both are accepted so
    // opening a chat never depends on which one the database returns.
    final result = await _supabase.rpc<dynamic>(
      'get_or_create_direct_chat',
      params: {'target_profile_id': trimmedProfileId},
    );
    final row = _singleRow(result);
    if (row == null || row.isEmpty) {
      throw Exception('Unable to start direct chat');
    }

    return ChatConversationDto.fromJson(row);
  }

  @override
  Future<ChatMessageDto> sendMessage(
    String conversationId,
    String body, {
    String? messageId,
  }) async {
    final trimmedBody = body.trim();
    if (trimmedBody.length > 10000) {
      throw ArgumentError('Messages must be at most 10000 characters');
    }
    if (trimmedBody.isEmpty) {
      throw ArgumentError.value(body, 'body', 'Message body cannot be empty');
    }

    final userId = _currentAuthUserId();
    try {
      final row = await _supabase
          .from('chat_messages')
          .insert({
            if (messageId != null) 'id': messageId,
            'conversation_id': conversationId,
            'sender_id': userId,
            'body': trimmedBody,
          })
          .select('id, conversation_id, sender_id, body, created_at')
          .single();
      return ChatMessageDto.fromJson(row);
    } on PostgrestException catch (error) {
      // A timed-out response may have committed. Retry the same ID, then read
      // that exact owned message on a primary-key conflict instead of resending.
      if (error.code != '23505' || messageId == null) rethrow;
      final row = await _supabase
          .from('chat_messages')
          .select('id, conversation_id, sender_id, body, created_at')
          .eq('id', messageId)
          .eq('conversation_id', conversationId)
          .eq('sender_id', userId)
          .single();
      final existing = ChatMessageDto.fromJson(row);
      if (existing.body != trimmedBody) rethrow;
      return existing;
    }
  }

  static int _channelId = 0;
  final _typingChannels = <String, RealtimeChannel>{};

  Object? _subscriptionFailure(RealtimeSubscribeStatus status, Object? error) {
    if (error != null) return error;
    if (status == RealtimeSubscribeStatus.timedOut) {
      return TimeoutException('Chat subscription timed out');
    }
    if (status == RealtimeSubscribeStatus.channelError ||
        status == RealtimeSubscribeStatus.closed) {
      return StateError('Chat connection interrupted');
    }
    return null;
  }

  @override
  Future<Map<String, int>> getUnreadCounts() async {
    _currentAuthUserId();
    final rows = await _supabase.rpc<List<dynamic>>('get_chat_unread_counts');
    return {
      for (final row in rows)
        row['conversation_id'] as String: (row['unread_count'] as num).toInt(),
    };
  }

  @override
  Future<void> markRead(String conversationId, String messageId) async {
    _currentAuthUserId();
    await _supabase.rpc(
      'mark_chat_read',
      params: {'p_conversation_id': conversationId, 'p_message_id': messageId},
    );
  }

  @override
  Stream<ChatMessageDto?> subscribeToInbox() {
    final userId = _currentAuthUserId();
    final controller = StreamController<ChatMessageDto?>();
    Timer? timer;
    var cancelled = false;
    void synchronize() {
      if (!cancelled &&
          !controller.isClosed &&
          _supabase.auth.currentUser?.id == userId) {
        controller.add(null);
      }
    }

    final channel = _supabase
        .channel('chat-inbox:$userId:${_channelId++}')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'chat_messages',
          callback: (payload) {
            if (!cancelled &&
                !controller.isClosed &&
                _supabase.auth.currentUser?.id == userId) {
              try {
                controller.add(ChatMessageDto.fromJson(payload.newRecord));
              } catch (error, stack) {
                controller.addError(error, stack);
              }
            }
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'chat_members',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'profile_id',
            value: userId,
          ),
          callback: (_) => synchronize(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'chat_conversations',
          callback: (_) => synchronize(),
        );
    controller.onListen = () {
      channel.subscribe((status, error) {
        if (status == RealtimeSubscribeStatus.subscribed) synchronize();
        final failure = _subscriptionFailure(status, error);
        if (!cancelled && failure != null && !controller.isClosed) {
          controller.addError(failure);
        }
      });
      // Reconcile even if a publication is misconfigured or a socket is stale.
      timer = Timer.periodic(const Duration(seconds: 30), (_) => synchronize());
    };
    controller.onCancel = () async {
      cancelled = true;
      timer?.cancel();
      await _supabase.removeChannel(channel);
    };
    return controller.stream;
  }

  @override
  Stream<ChatMessageDto> subscribeToMessages(
    String conversationId, {
    void Function()? onSynchronize,
  }) {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) {
      return Stream.error(StateError('User is not authenticated'));
    }
    final controller = StreamController<ChatMessageDto>();
    Timer? timer;
    var cancelled = false;
    var subscribed = false;
    bool getActive() => !cancelled && _supabase.auth.currentUser?.id == userId;
    void synchronize() {
      if (getActive()) onSynchronize?.call();
    }

    final channel = _supabase
        .channel('chat:$conversationId:${_channelId++}')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'chat_messages',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'conversation_id',
            value: conversationId,
          ),
          callback: (payload) {
            if (getActive()) {
              try {
                controller.add(ChatMessageDto.fromJson(payload.newRecord));
              } catch (error, stack) {
                controller.addError(error, stack);
              }
            }
          },
        );
    controller.onListen = () {
      channel.subscribe((status, error) {
        subscribed = status == RealtimeSubscribeStatus.subscribed;
        // Every successful join closes the initial fetch/subscribe gap and
        // catches up inserts missed during a disconnected interval.
        if (status == RealtimeSubscribeStatus.subscribed) {
          synchronize();
        }
        final failure = _subscriptionFailure(status, error);
        if (failure != null && getActive()) controller.addError(failure);
      });
      // Normal delivery is event-driven. Only degraded channels need polling;
      // every successful rejoin already reconciles missed persisted messages.
      timer = Timer.periodic(const Duration(seconds: 30), (_) {
        if (!subscribed) synchronize();
      });
    };
    controller.onCancel = () async {
      cancelled = true;
      timer?.cancel();
      await _supabase.removeChannel(channel);
    };
    return controller.stream;
  }

  @override
  Future<void> sendTypingIndicator(String conversationId, bool isTyping) async {
    final profileId = _currentAuthUserId();
    final channel = _typingChannels['$profileId:$conversationId'];
    // Reuse the open thread's private channel; typing must not create a new
    // channel and HTTP broadcast request for every keystroke/idle transition.
    if (channel == null) return;
    await channel.sendBroadcastMessage(
      event: 'typing.changed',
      payload: {
        'conversation_id': conversationId,
        'profile_id': profileId,
        'is_typing': isTyping,
      },
    );
  }

  @override
  Stream<ChatTypingEventEntity> subscribeToTypingIndicators(
    String conversationId,
  ) {
    final currentProfileId = _supabase.auth.currentUser?.id;
    if (currentProfileId == null) {
      return Stream.error(StateError('User is not authenticated'));
    }
    final key = '$currentProfileId:$conversationId';
    var cancelled = false;
    late final RealtimeChannel channel;
    final controller = StreamController<ChatTypingEventEntity>();

    channel = _supabase
        .channel(
          'chat-typing:$conversationId',
          opts: const RealtimeChannelConfig(private: true),
        )
        .onBroadcast(
          event: 'typing.changed',
          callback: (payload) {
            final json = _typingPayload(payload);
            if (json == null) {
              return;
            }

            final profileId = json['profile_id'] as String?;
            final isTyping = json['is_typing'] as bool?;
            if (profileId == null ||
                profileId == currentProfileId ||
                isTyping == null) {
              return;
            }

            if (cancelled ||
                controller.isClosed ||
                _supabase.auth.currentUser?.id != currentProfileId) {
              return;
            }

            controller.add(
              ChatTypingEventEntity(profileId: profileId, isTyping: isTyping),
            );
          },
        );

    controller.onListen = () {
      _typingChannels[key] = channel;
      channel.subscribe();
    };
    controller.onCancel = () async {
      cancelled = true;
      if (identical(_typingChannels[key], channel)) _typingChannels.remove(key);
      await _supabase.removeChannel(channel);
    };

    return controller.stream;
  }

  @override
  Future<bool> isOtherPersonBlocked(String conversationId) async {
    final result = await _supabase.rpc<dynamic>(
      'get_chat_block_state',
      params: {'p_conversation_id': conversationId},
    );
    return result == true;
  }

  @override
  Future<void> setOtherPersonBlocked(
    String conversationId,
    bool blocked,
  ) async {
    await _supabase.rpc<dynamic>(
      'set_chat_block',
      params: {'p_conversation_id': conversationId, 'p_blocked': blocked},
    );
  }

  @override
  Future<void> reportChat(
    String conversationId,
    ChatReportReason reason, {
    String? details,
    String? messageId,
  }) async {
    await _supabase.rpc<dynamic>(
      'report_chat',
      params: {
        'p_conversation_id': conversationId,
        'p_reason': reason.code,
        'p_details': details,
        'p_message_id': messageId,
      },
    );
  }

  String _currentAuthUserId() {
    final id = _supabase.auth.currentUser?.id;
    if (id == null || id.isEmpty) {
      throw Exception('User is not authenticated');
    }
    return id;
  }

  Map<String, dynamic>? _asJsonMap(Object? value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return Map<String, dynamic>.from(value);
    return null;
  }

  Map<String, dynamic>? _typingPayload(Map<String, dynamic> payload) {
    final direct = _asJsonMap(payload);
    if (direct != null && direct.containsKey('profile_id')) {
      return direct;
    }

    final nested = _asJsonMap(payload['payload']);
    if (nested != null && nested.containsKey('profile_id')) {
      return nested;
    }

    return null;
  }
}
