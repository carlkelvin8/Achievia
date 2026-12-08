import 'package:achievia/core/utils/auth_error_utils.dart';
import 'dart:async';
import 'dart:math';

import 'package:achievia/domain/entities/api/chat/chat_conversation_entity.dart';
import 'package:achievia/domain/entities/api/chat/chat_message_entity.dart';
import 'package:achievia/domain/entities/api/chat/chat_person_entity.dart';
import 'package:achievia/domain/entities/api/chat/chat_report_reason.dart';
import 'package:achievia/domain/use_cases/chat/chat_use_case.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:get_it/get_it.dart';

final sl = GetIt.instance;

final chatUseCaseProvider = Provider<ChatUseCase>((ref) => sl<ChatUseCase>());

final chatConversationsProvider = FutureProvider<List<ChatConversationEntity>>((
  ref,
) {
  return ref.read(chatUseCaseProvider).getConversations();
});

final chatPeopleSearchProvider = FutureProvider.autoDispose
    .family<List<ChatPersonEntity>, String>((ref, query) {
      final trimmedQuery = query.trim();
      if (!isChatPeopleAutocompleteActive(trimmedQuery)) {
        return Future.value([]);
      }
      return ref.read(chatUseCaseProvider).searchPeople(trimmedQuery);
    });

bool isChatPeopleAutocompleteActive(String query) => query.trim().length >= 2;

/// Worded so it does not say who blocked whom.
const chatBlockedMessage = 'This message could not be delivered.';

class ChatThreadState {
  final bool isLoading;
  final bool isSending;
  final bool hasLoadedHistory;
  final String? errorMessage;
  final List<ChatMessageEntity> messages;
  final Set<String> typingProfileIds;

  /// The current user blocked the other person in this direct chat.
  final bool isBlockedByMe;

  const ChatThreadState({
    this.isLoading = false,
    this.isSending = false,
    this.hasLoadedHistory = false,
    this.errorMessage,
    this.messages = const [],
    this.typingProfileIds = const {},
    this.isBlockedByMe = false,
  });

  bool get isAnyoneTyping => typingProfileIds.isNotEmpty;

  ChatThreadState copyWith({
    bool? isLoading,
    bool? isSending,
    bool? hasLoadedHistory,
    Object? errorMessage = _unchanged,
    List<ChatMessageEntity>? messages,
    Set<String>? typingProfileIds,
    bool? isBlockedByMe,
  }) {
    return ChatThreadState(
      isLoading: isLoading ?? this.isLoading,
      isSending: isSending ?? this.isSending,
      hasLoadedHistory: hasLoadedHistory ?? this.hasLoadedHistory,
      errorMessage: errorMessage == _unchanged
          ? this.errorMessage
          : errorMessage as String?,
      messages: messages ?? this.messages,
      typingProfileIds: typingProfileIds ?? this.typingProfileIds,
      isBlockedByMe: isBlockedByMe ?? this.isBlockedByMe,
    );
  }

  ChatThreadState appendMessage(ChatMessageEntity message) {
    if (messages.any((existing) => existing.id == message.id)) {
      return this;
    }

    return copyWith(messages: _sortMessages([...messages, message]));
  }

  ChatThreadState applyTypingIndicator({
    required String profileId,
    required bool isTyping,
  }) {
    final nextTypingProfileIds = {...typingProfileIds};
    if (isTyping) {
      nextTypingProfileIds.add(profileId);
    } else {
      nextTypingProfileIds.remove(profileId);
    }

    return copyWith(typingProfileIds: nextTypingProfileIds);
  }
}

const Object _unchanged = Object();

final chatThreadProvider = NotifierProvider.autoDispose
    .family<ChatThreadNotifier, ChatThreadState, String>(
      ChatThreadNotifier.new,
    );

class ChatThreadNotifier extends Notifier<ChatThreadState> {
  final String conversationId;

  ChatThreadNotifier(this.conversationId);

  late TextEditingController composerController;
  StreamSubscription<ChatMessageEntity>? _messagesSubscription;
  StreamSubscription? _typingSubscription;
  Timer? _typingIdleTimer;

  /// Clears a remote "is typing" flag when no update arrives. The sender
  /// stops after 3 seconds of idling, but a closed app never sends `false`.
  final Map<String, Timer> _remoteTypingTimers = {};
  static const _remoteTypingTimeout = Duration(seconds: 6);
  var _lastTypingSent = false;
  var _isDisposed = false;
  Object _run = Object();
  String? _pendingMessageId;
  String? _pendingBody;
  bool _synchronizeAfterLoad = false;

  @override
  ChatThreadState build() {
    _run = Object();
    _isDisposed = false;
    _lastTypingSent = false;
    _pendingMessageId = null;
    _pendingBody = null;
    _synchronizeAfterLoad = false;
    ++_loadVersion;
    composerController = TextEditingController();
    composerController.addListener(_onComposerChanged);
    ref.onDispose(() {
      _isDisposed = true;
      composerController.removeListener(_onComposerChanged);
      _typingIdleTimer?.cancel();
      for (final timer in _remoteTypingTimers.values) {
        timer.cancel();
      }
      _remoteTypingTimers.clear();
      _messagesSubscription?.cancel();
      _typingSubscription?.cancel();
      if (_lastTypingSent) {
        unawaited(_sendTypingIndicator(false));
      }
      composerController.dispose();
    });

    final run = _run;
    Future<void>.microtask(() {
      if (_isCurrent(run)) unawaited(load());
    });
    Future<void>.microtask(() {
      if (_isCurrent(run)) unawaited(_loadBlockState());
    });
    _subscribe();
    _subscribeToTyping();

    return ChatThreadState(
      isLoading: true,
      messages: ref.read(chatHistoryCacheProvider)[conversationId] ?? const [],
    );
  }

  bool _isCurrent(Object run) => !_isDisposed && identical(run, _run);

  void _cacheMessages() {
    ref
        .read(chatHistoryCacheProvider.notifier)
        .save(conversationId, state.messages);
  }

  int _loadVersion = 0;

  Future<void> load() async {
    final run = _run;
    final version = ++_loadVersion;
    if (!_isCurrent(run) || version != _loadVersion) {
      return;
    }
    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      final messages = await ref
          .read(chatUseCaseProvider)
          .getMessages(conversationId);
      if (!_isCurrent(run) || version != _loadVersion) {
        return;
      }
      state = state.copyWith(
        isLoading: false,
        errorMessage: null,
        hasLoadedHistory: true,
        messages: _sortMessages(
          {
            for (final message in [...messages, ...state.messages])
              if (message.conversationId == conversationId) message.id: message,
          }.values.toList(),
        ),
      );
      _cacheMessages();
    } catch (error) {
      if (!_isCurrent(run) || version != _loadVersion) {
        return;
      }
      state = state.copyWith(
        isLoading: false,
        errorMessage: userFacingError(error),
      );
    } finally {
      if (_isCurrent(run) && version == _loadVersion && _synchronizeAfterLoad) {
        _synchronizeAfterLoad = false;
        unawaited(load());
      }
    }
  }

  /// A failure here must not break the chat: the server still enforces a block
  /// when a message is sent.
  Future<void> _loadBlockState() async {
    final run = _run;
    try {
      final blocked = await ref
          .read(chatUseCaseProvider)
          .isOtherPersonBlocked(conversationId);
      if (!_isCurrent(run)) return;
      state = state.copyWith(isBlockedByMe: blocked);
    } catch (error) {
      debugPrint('Chat block state was not loaded: ${error.runtimeType}');
    }
  }

  /// Returns false, with an error on the screen, when the change failed.
  Future<bool> setBlocked(bool blocked) async {
    final run = _run;
    try {
      await ref
          .read(chatUseCaseProvider)
          .setOtherPersonBlocked(conversationId, blocked);
      if (!_isCurrent(run)) return true;
      if (blocked) composerController.clear();
      state = state.copyWith(isBlockedByMe: blocked, errorMessage: null);
      ref.invalidate(chatConversationsProvider);
      return true;
    } catch (error) {
      if (_isCurrent(run)) {
        state = state.copyWith(errorMessage: userFacingError(error));
      }
      return false;
    }
  }

  /// Returns false, with an error on the screen, when the report failed.
  Future<bool> report(
    ChatReportReason reason, {
    String? details,
    String? messageId,
  }) async {
    final run = _run;
    try {
      await ref
          .read(chatUseCaseProvider)
          .reportChat(
            conversationId,
            reason,
            details: details,
            messageId: messageId,
          );
      return true;
    } catch (error) {
      if (_isCurrent(run)) {
        state = state.copyWith(errorMessage: userFacingError(error));
      }
      return false;
    }
  }

  void _subscribe() {
    final run = _run;
    _messagesSubscription?.cancel();
    _messagesSubscription = ref
        .read(chatUseCaseProvider)
        .subscribeToMessages(
          conversationId,
          onSynchronize: () {
            if (!_isCurrent(run)) return;
            if (state.isLoading) {
              _synchronizeAfterLoad = true;
            } else {
              unawaited(load());
            }
          },
        )
        .listen(
          (message) {
            if (!_isCurrent(run)) {
              return;
            }
            if (message.conversationId != conversationId) return;
            final next = state.appendMessage(message);
            if (identical(next, state)) return;
            state = next;
            _cacheMessages();
            if (!state.hasLoadedHistory && !state.isLoading) unawaited(load());
            // The account-wide inbox coalesces preview/unread refreshes.
          },
          onError: (Object error) {
            if (!_isCurrent(run)) {
              return;
            }
            state = state.copyWith(errorMessage: userFacingError(error));
          },
        );
  }

  void _subscribeToTyping() {
    final run = _run;
    _typingSubscription?.cancel();
    _typingSubscription = ref
        .read(chatUseCaseProvider)
        .subscribeToTypingIndicators(conversationId)
        .listen(
          (event) {
            if (!_isCurrent(run)) {
              return;
            }
            _remoteTypingTimers.remove(event.profileId)?.cancel();
            if (event.isTyping) {
              _remoteTypingTimers[event.profileId] = Timer(
                _remoteTypingTimeout,
                () {
                  _remoteTypingTimers.remove(event.profileId);
                  if (!_isCurrent(run)) return;
                  state = state.applyTypingIndicator(
                    profileId: event.profileId,
                    isTyping: false,
                  );
                },
              );
            }
            state = state.applyTypingIndicator(
              profileId: event.profileId,
              isTyping: event.isTyping,
            );
          },
          onError: (Object error) {
            if (!_isCurrent(run)) {
              return;
            }
            state = state.copyWith(errorMessage: userFacingError(error));
          },
        );
  }

  void _onComposerChanged() {
    if (_isDisposed) {
      return;
    }

    final isTyping = composerController.text.trim().isNotEmpty;
    if (isTyping) {
      if (!_lastTypingSent) {
        unawaited(_sendTypingIndicator(true));
      }
      _typingIdleTimer?.cancel();
      _typingIdleTimer = Timer(const Duration(seconds: 3), () {
        unawaited(_sendTypingIndicator(false));
      });
      return;
    }

    _typingIdleTimer?.cancel();
    if (_lastTypingSent) {
      unawaited(_sendTypingIndicator(false));
    }
  }

  Future<void> _sendTypingIndicator(bool isTyping) async {
    if (_lastTypingSent == isTyping) {
      return;
    }
    _lastTypingSent = isTyping;
    try {
      await ref
          .read(chatUseCaseProvider)
          .sendTypingIndicator(conversationId, isTyping);
    } catch (_) {
      // Typing indicators are ephemeral; message send/read should not fail
      // because a transient presence broadcast failed.
    }
  }

  Future<void> send() async {
    final run = _run;
    if (!_isCurrent(run) || state.isSending) {
      return;
    }
    final body = composerController.text.trim();
    if (body.isEmpty) {
      return;
    }

    if (_pendingBody != body) {
      _pendingBody = body;
      _pendingMessageId = _newMessageId();
    }
    final messageId = _pendingMessageId!;
    final useCase = ref.read(chatUseCaseProvider);
    state = state.copyWith(isSending: true, errorMessage: null);
    unawaited(_sendTypingIndicator(false));

    try {
      final message = await useCase.sendMessage(
        conversationId,
        body,
        messageId: messageId,
      );
      if (!_isCurrent(run)) {
        return;
      }
      _pendingMessageId = null;
      _pendingBody = null;
      if (composerController.text.trim() == body) composerController.clear();
      state = state
          .appendMessage(message)
          .copyWith(isSending: false, errorMessage: null);
      _cacheMessages();
      ref.invalidate(chatConversationsProvider);
    } catch (error) {
      if (!_isCurrent(run)) {
        return;
      }
      state = state.copyWith(
        isSending: false,
        errorMessage: error.toString().contains('chat_blocked')
            ? chatBlockedMessage
            : userFacingError(error),
      );
    }
  }
}

List<ChatMessageEntity> _sortMessages(List<ChatMessageEntity> messages) {
  return [...messages]..sort((a, b) {
    final time = a.createdAt.compareTo(b.createdAt);
    return time == 0 ? a.id.compareTo(b.id) : time;
  });
}

/// Retain recent histories while their screen/subscriptions are disposed.
/// Cleared along with all other private account state on sign out/switch.
final chatHistoryCacheProvider =
    NotifierProvider<ChatHistoryCache, Map<String, List<ChatMessageEntity>>>(
      ChatHistoryCache.new,
    );

class ChatHistoryCache extends Notifier<Map<String, List<ChatMessageEntity>>> {
  @override
  Map<String, List<ChatMessageEntity>> build() => {};
  void save(String conversationId, List<ChatMessageEntity> messages) {
    final next = {...state}..remove(conversationId);
    next[conversationId] = List.unmodifiable(messages);
    if (next.length > 20) next.remove(next.keys.first);
    state = next;
  }
}

// UUID v4 uses the SDK's secure random source; no extra application dependency.
final _messageRandom = Random.secure();
String _newMessageId() {
  final bytes = List.generate(16, (_) => _messageRandom.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}
