// Opt-in staging test. Uses two real Auth sessions and the actual datasource.
// See docs/MESSAGING_AUDIT_2026-11-08.md for environment variables and limits.
import 'dart:async';
import 'dart:io';

import 'package:achievia/data/data_source/chat/chat_remote_datasource.dart';
import 'package:achievia/data/models/chat/chat_message_dto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _LiveHttpOverrides extends HttpOverrides {}

void main() {
  final env = Platform.environment;
  const requiredNames = [
    'CHAT_TEST_URL',
    'CHAT_TEST_ANON_KEY',
    'CHAT_TEST_A_EMAIL',
    'CHAT_TEST_A_PASSWORD',
    'CHAT_TEST_B_EMAIL',
    'CHAT_TEST_B_PASSWORD',
  ];
  final enabled = env['RUN_LIVE_CHAT_TESTS'] == '1';
  test(
    'staging: two Auth users exchange persisted realtime messages and read receipts',
    () async {
      for (final name in requiredNames) {
        expect(env[name], isNotNull, reason: 'Set $name for the staging test');
        expect(env[name], isNotEmpty, reason: 'Set $name for the staging test');
      }
      await HttpOverrides.runWithHttpOverrides(() async {
        final a = SupabaseClient(
          env['CHAT_TEST_URL']!,
          env['CHAT_TEST_ANON_KEY']!,
        );
        final b = SupabaseClient(
          env['CHAT_TEST_URL']!,
          env['CHAT_TEST_ANON_KEY']!,
        );
        final subscriptions = <StreamSubscription>[];
        try {
          await a.auth.signInWithPassword(
            email: env['CHAT_TEST_A_EMAIL']!,
            password: env['CHAT_TEST_A_PASSWORD']!,
          );
          await b.auth.signInWithPassword(
            email: env['CHAT_TEST_B_EMAIL']!,
            password: env['CHAT_TEST_B_PASSWORD']!,
          );
          expect(a.auth.currentUser!.id, isNot(b.auth.currentUser!.id));
          final sourceA = ChatRemoteDatasource(client: a);
          final sourceB = ChatRemoteDatasource(client: b);
          final chat = await sourceA.startDirectConversation(
            b.auth.currentUser!.id,
          );
          final received = <String, ChatMessageDto>{};
          final joins = StreamController<void>.broadcast();
          final arrivals = StreamController<void>.broadcast();
          final errors = <Object>[];
          subscriptions.add(
            sourceB
                .subscribeToMessages(
                  chat.id,
                  onSynchronize: () => joins.add(null),
                )
                .listen((message) {
                  received[message.id] = message;
                  arrivals.add(null);
                }, onError: errors.add),
          );
          Future<void> waitUntil(bool Function() condition) async {
            if (condition()) return;
            await arrivals.stream
                .firstWhere((_) => condition())
                .timeout(const Duration(seconds: 20));
          }

          try {
            await joins.stream.first.timeout(const Duration(seconds: 20));
            final baseline = (await sourceB.getUnreadCounts())[chat.id] ?? 0;
            final marker =
                'Achievia messaging QA ${DateTime.now().toUtc().toIso8601String()}';
            final first = await sourceA.sendMessage(chat.id, '$marker single');
            await waitUntil(() => received.containsKey(first.id));
            expect(errors, isEmpty);
            expect(
              (await sourceB.getMessages(chat.id)).any((m) => m.id == first.id),
              isTrue,
            );
            expect((await sourceB.getUnreadCounts())[chat.id], baseline + 1);
            await sourceB.markRead(chat.id, first.id);
            expect((await sourceB.getUnreadCounts())[chat.id], 0);

            final burst = await Future.wait([
              for (var i = 0; i < 5; i++)
                sourceA.sendMessage(chat.id, '$marker burst $i'),
              sourceB.sendMessage(chat.id, '$marker simultaneous reply'),
            ]);
            await waitUntil(
              () => burst.every((m) => received.containsKey(m.id)),
            );
            expect((await sourceB.getUnreadCounts())[chat.id], 5);
            final history = await sourceB.getMessages(chat.id);
            expect(history.map((m) => m.id).toSet().length, history.length);
            expect(
              burst.every((m) => history.any((saved) => saved.id == m.id)),
              isTrue,
            );

            // Interrupt B's transport, write while offline, then verify rejoin +
            // persisted catch-up through the same synchronization callback.
            await b.realtime.disconnect();
            final missed = await sourceA.sendMessage(
              chat.id,
              '$marker reconnect',
            );
            final rejoined = joins.stream.first.timeout(
              const Duration(seconds: 20),
            );
            // Test-only fault injection: resume the transport after disconnect.
            // Production reconnects are managed by the existing Supabase SDK.
            // ignore: invalid_use_of_internal_member
            await b.realtime.connect();
            await rejoined;
            final recovered = await sourceB.getMessages(chat.id);
            expect(recovered.any((m) => m.id == missed.id), isTrue);
            await sourceB.markRead(chat.id, recovered.last.id);
            expect((await sourceB.getUnreadCounts())[chat.id], 0);

            // New datasource and HTTP fetch exercise reopening from persistence.
            final reopened = await ChatRemoteDatasource(
              client: b,
            ).getMessages(chat.id);
            expect(reopened.any((m) => m.id == missed.id), isTrue);
          } finally {
            for (final subscription in subscriptions) {
              await subscription.cancel();
            }
            await joins.close();
            await arrivals.close();
          }
        } finally {
          await a.dispose();
          await b.dispose();
        }
      }, _LiveHttpOverrides());
    },
    skip: !enabled
        ? 'Requires dedicated staging Auth credentials; set RUN_LIVE_CHAT_TESTS=1'
        : false,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
