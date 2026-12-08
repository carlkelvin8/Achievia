import 'dart:async';
import 'dart:convert';

import 'package:achievia/data/data_source/chat/chat_remote_datasource.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _user = '00000000-0000-0000-0000-000000000001';

class _Channel extends RealtimeChannel {
  _Channel(super.topic, super.socket, {super.params});
  void Function(RealtimeSubscribeStatus, Object?)? status;
  final changes = <String, void Function(PostgresChangePayload)>{};
  final filters = <String, PostgresChangeFilter?>{};
  void Function(Map<String, dynamic>)? broadcast;
  int sends = 0;

  @override
  RealtimeChannel subscribe([
    void Function(RealtimeSubscribeStatus, Object?)? callback,
    Duration? timeout,
  ]) {
    status = callback;
    return this;
  }

  @override
  RealtimeChannel onPostgresChanges({
    required PostgresChangeEvent event,
    String? schema,
    String? table,
    PostgresChangeFilter? filter,
    required void Function(PostgresChangePayload) callback,
  }) {
    changes[table!] = callback;
    filters[table] = filter;
    return this;
  }

  @override
  RealtimeChannel onBroadcast({
    required String event,
    required void Function(Map<String, dynamic>) callback,
  }) {
    broadcast = callback;
    return this;
  }

  @override
  Future<ChannelResponse> sendBroadcastMessage({
    required String event,
    required Map<String, dynamic> payload,
  }) async {
    sends++;
    return ChannelResponse.ok;
  }

  void insert(String id) => changes['chat_messages']!(
    PostgresChangePayload(
      schema: 'public',
      table: 'chat_messages',
      commitTimestamp: DateTime.utc(2026),
      eventType: PostgresChangeEvent.insert,
      newRecord: {
        'id': id,
        'conversation_id': 'c1',
        'sender_id': 'other',
        'body': id,
        'created_at': '2026-11-08T00:00:00Z',
      },
      oldRecord: {},
      errors: null,
    ),
  );
}

class _Client extends SupabaseClient {
  _Client()
    : super(
        'https://example.test',
        'test-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
  final created = <_Channel>[];
  final configs = <RealtimeChannelConfig>[];
  final removed = <RealtimeChannel>[];
  @override
  RealtimeChannel channel(
    String name, {
    RealtimeChannelConfig opts = const RealtimeChannelConfig(),
  }) {
    final channel = _Channel(name, realtime, params: opts);
    configs.add(opts);
    created.add(channel);
    return channel;
  }

  @override
  Future<String> removeChannel(RealtimeChannel channel) async {
    removed.add(channel);
    return 'ok';
  }
}

void main() {
  test(
    'expired/signed-out session is a stream failure without opening channels',
    () async {
      final signedOut = _Client();
      addTearDown(signedOut.dispose);
      final source = ChatRemoteDatasource(client: signedOut);
      await expectLater(
        source.subscribeToMessages('c1'),
        emitsError(isA<StateError>()),
      );
      await expectLater(
        source.subscribeToTypingIndicators('c1'),
        emitsError(isA<StateError>()),
      );
      expect(signedOut.created, isEmpty);
    },
  );
  late _Client client;
  late ChatRemoteDatasource source;
  setUp(() async {
    client = _Client();
    await client.auth.recoverSession(
      jsonEncode({
        'access_token': 'test',
        'refresh_token': 'test',
        'token_type': 'bearer',
        'expires_in': 3600,
        'user': {
          'id': _user,
          'app_metadata': {},
          'user_metadata': {},
          'aud': 'authenticated',
          'created_at': '2026-11-08T00:00:00Z',
        },
      }),
    );
    source = ChatRemoteDatasource(client: client);
  });
  tearDown(() => client.dispose());

  testWidgets(
    'healthy delivery is immediate; timeout is reported and rejoin catches up',
    (tester) async {
      var syncs = 0;
      final received = <String>[];
      final errors = <Object>[];
      final subscription = source
          .subscribeToMessages('c1', onSynchronize: () => syncs++)
          .listen((message) => received.add(message.id), onError: errors.add);
      final channel = client.created.single;
      expect(
        channel.filters['chat_messages'].toString(),
        'conversation_id=eq.c1',
      );
      channel.status!(RealtimeSubscribeStatus.subscribed, null);
      channel.insert('m1');
      await tester.pump();
      expect(received, ['m1']);
      expect(syncs, 1);
      await tester.pump(const Duration(seconds: 60));
      expect(
        syncs,
        1,
        reason: 'healthy threads must not refetch all history on a timer',
      );
      channel.status!(RealtimeSubscribeStatus.timedOut, null);
      await tester.pump();
      expect(errors.single, isA<TimeoutException>());
      await tester.pump(const Duration(seconds: 30));
      expect(syncs, 2, reason: 'degraded channel has bounded reconciliation');
      channel.status!(RealtimeSubscribeStatus.subscribed, null);
      expect(syncs, 3);
      await subscription.cancel();
      channel.insert('m2');
      await tester.pump(const Duration(seconds: 60));
      expect(received, ['m1']);
      expect(syncs, 3);
      expect(client.removed, [channel]);
    },
  );

  testWidgets(
    'inbox filters membership, reports timeouts, and cancels its fallback',
    (tester) async {
      final events = <Object?>[];
      final errors = <Object>[];
      final subscription = source.subscribeToInbox().listen(
        events.add,
        onError: errors.add,
      );
      final channel = client.created.single;
      expect(
        channel.filters['chat_members'].toString(),
        'profile_id=eq.$_user',
      );
      channel.status!(RealtimeSubscribeStatus.subscribed, null);
      channel.status!(RealtimeSubscribeStatus.timedOut, null);
      await tester.pump();
      expect(events, [null]);
      expect(errors.single, isA<TimeoutException>());
      await subscription.cancel();
      await tester.pump(const Duration(seconds: 60));
      expect(events, [null]);
      expect(client.removed, [channel]);
    },
  );

  test(
    'typing reuses the open private channel and cancellation completes',
    () async {
      final subscription = source
          .subscribeToTypingIndicators('c1')
          .listen((_) {});
      final channel = client.created.single;
      expect(client.configs.single.private, isTrue);
      await source.sendTypingIndicator('c1', true);
      await source.sendTypingIndicator('c1', false);
      expect(client.created, hasLength(1));
      expect(channel.sends, 2);
      await subscription.cancel().timeout(const Duration(seconds: 2));
      await source.sendTypingIndicator('c1', true);
      expect(channel.sends, 2);
      expect(client.removed, [channel]);
    },
  );
}
