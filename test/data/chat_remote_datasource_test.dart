import 'dart:convert';
import 'package:achievia/data/data_source/chat/chat_remote_datasource.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const userId = '00000000-0000-0000-0000-000000000001';
const conversationId = '00000000-0000-0000-0000-000000000002';
Map<String, dynamic> message(int id) => {
  'id': '$id',
  'conversation_id': conversationId,
  'sender_id': userId,
  'body': 'Message $id',
  'created_at': '2026-09-27T00:00:00Z',
};

void main() {
  Future<SupabaseClient> clientFor(
    Future<http.Response> Function(http.Request) handler,
  ) async {
    final client = SupabaseClient(
      'https://example.test',
      'test-key',
      httpClient: MockClient((request) async {
        final response = await handler(request);
        return http.Response.bytes(
          response.bodyBytes,
          response.statusCode,
          request: request,
          headers: {'content-type': 'application/json', ...response.headers},
        );
      }),
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    await client.auth.recoverSession(
      jsonEncode({
        'access_token': 'test',
        'refresh_token': 'test',
        'token_type': 'bearer',
        'expires_in': 3600,
        'user': {
          'id': userId,
          'app_metadata': {},
          'user_metadata': {},
          'aud': 'authenticated',
          'created_at': '2026-09-27T00:00:00Z',
        },
      }),
    );
    addTearDown(client.dispose);
    return client;
  }

  test('direct chat decodes the actual JSON object RPC contract', () async {
    final client = await clientFor((request) async {
      expect(request.url.path, endsWith('/rpc/get_or_create_direct_chat'));
      return http.Response(
        jsonEncode({
          'id': conversationId,
          'type': 'direct',
          'title': 'Partner',
          'created_by': userId,
          'created_at': '2026-09-27T00:00:00Z',
          'updated_at': '2026-09-27T00:00:00Z',
        }),
        200,
        request: request,
        headers: {'content-type': 'application/json'},
      );
    });
    final result = await ChatRemoteDatasource(
      client: client,
    ).startDirectConversation(conversationId);
    expect(result.id, conversationId);
  });

  test(
    'direct chat also accepts the one-element list the database sends',
    () async {
      final client = await clientFor((request) async {
        return http.Response(
          jsonEncode([
            {
              'id': conversationId,
              'type': 'direct',
              'title': 'Partner',
              'created_by': userId,
              'created_at': '2026-09-27T00:00:00Z',
              'updated_at': '2026-09-27T00:00:00Z',
            },
          ]),
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      });
      final result = await ChatRemoteDatasource(
        client: client,
      ).startDirectConversation(conversationId);
      expect(result.id, conversationId);
      expect(result.title, 'Partner');
    },
  );

  test('an empty direct chat result is a clear failure', () async {
    final client = await clientFor((request) async {
      return http.Response(
        jsonEncode(<Object>[]),
        200,
        request: request,
        headers: {'content-type': 'application/json'},
      );
    });
    expect(
      () => ChatRemoteDatasource(
        client: client,
      ).startDirectConversation(conversationId),
      throwsException,
    );
  });

  test(
    'loads every history page in chronological order with a stable cursor',
    () async {
      var pages = 0;
      final client = await clientFor((request) async {
        if (request.url.path.endsWith('/chat_members')) {
          expect(request.url.queryParameters['profile_id'], 'eq.$userId');
          expect(
            request.url.queryParameters['conversation_id'],
            'eq.$conversationId',
          );
          return http.Response(
            jsonEncode([
              {'conversation_id': conversationId},
            ]),
            200,
          );
        }
        expect(
          request.url.queryParameters['conversation_id'],
          'eq.$conversationId',
        );
        expect(
          request.url.queryParameters['order'],
          'created_at.asc.nullslast,id.asc.nullslast',
        );
        expect(request.url.queryParameters['limit'], '500');
        pages++;
        // Simulate a server row cap smaller than the requested page size.
        if (pages == 1) {
          return http.Response(jsonEncode([message(101), message(102)]), 200);
        }
        expect(request.url.queryParameters['or'], contains('id.gt.102'));
        return http.Response('[]', 200);
      });
      final rows = await ChatRemoteDatasource(
        client: client,
      ).getMessages(conversationId);
      expect(rows.map((row) => row.id), ['101', '102']);
      expect(pages, 2);
    },
  );

  test(
    'history longer than the server row cap is loaded without gaps',
    () async {
      var offset = 0;
      final client = await clientFor((request) async {
        if (request.url.path.endsWith('/chat_members')) {
          return http.Response(
            jsonEncode([
              {'conversation_id': conversationId},
            ]),
            200,
          );
        }
        if (offset > 0) {
          expect(
            request.url.queryParameters['or'],
            contains('id.gt.${offset.toString().padLeft(4, '0')}'),
          );
        }
        final end = (offset + 250).clamp(0, 1050);
        final rows = [
          for (var i = offset + 1; i <= end; i++)
            {...message(i), 'id': i.toString().padLeft(4, '0')},
        ];
        offset = end;
        return http.Response(jsonEncode(rows), 200);
      });
      final rows = await ChatRemoteDatasource(
        client: client,
      ).getMessages(conversationId);
      expect(rows, hasLength(1050));
      expect(rows.map((m) => m.id).toSet(), hasLength(1050));
      expect(rows.first.id, '0001');
      expect(rows.last.id, '1050');
    },
  );

  test(
    'denied membership is an error rather than a false empty history',
    () async {
      var calls = 0;
      final client = await clientFor((request) async {
        calls++;
        expect(request.url.path, endsWith('/chat_members'));
        return http.Response('[]', 200);
      });
      await expectLater(
        ChatRemoteDatasource(client: client).getMessages(conversationId),
        throwsStateError,
      );
      expect(calls, 1);
    },
  );

  test(
    'read receipt sends a displayed message ID, not the client clock',
    () async {
      final client = await clientFor((request) async {
        expect(request.url.path, endsWith('/rpc/mark_chat_read'));
        expect(jsonDecode(request.body), {
          'p_conversation_id': conversationId,
          'p_message_id': 'm1',
        });
        return http.Response('', 204);
      });
      await ChatRemoteDatasource(client: client).markRead(conversationId, 'm1');
    },
  );

  test(
    'unread counts are decoded from the authoritative database response',
    () async {
      final client = await clientFor((request) async {
        expect(request.url.path, endsWith('/rpc/get_chat_unread_counts'));
        return http.Response(
          jsonEncode([
            {'conversation_id': conversationId, 'unread_count': 3},
          ]),
          200,
        );
      });
      expect(await ChatRemoteDatasource(client: client).getUnreadCounts(), {
        conversationId: 3,
      });
    },
  );

  test(
    'retry of a committed message returns the same owned row after conflict',
    () async {
      var calls = 0;
      final client = await clientFor((request) async {
        calls++;
        if (request.method == 'POST') {
          expect(jsonDecode(request.body)['id'], '1');
          return http.Response(
            jsonEncode({'code': '23505', 'message': 'duplicate key'}),
            409,
          );
        }
        expect(request.url.queryParameters['id'], 'eq.1');
        expect(request.url.queryParameters['sender_id'], 'eq.$userId');
        expect(
          request.url.queryParameters['conversation_id'],
          'eq.$conversationId',
        );
        return http.Response(jsonEncode(message(1)), 200);
      });
      final row = await ChatRemoteDatasource(
        client: client,
      ).sendMessage(conversationId, 'Message 1', messageId: '1');
      expect(row.id, '1');
      expect(calls, 2);
    },
  );

  test(
    'successful message insert has no fallible follow-up write or broadcast',
    () async {
      var calls = 0;
      final client = await clientFor((request) async {
        calls++;
        expect(request.method, 'POST');
        expect(request.url.path, endsWith('/chat_messages'));
        return http.Response(
          jsonEncode(message(1)),
          201,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      });
      final source = ChatRemoteDatasource(client: client);
      expect((await source.sendMessage(conversationId, 'Hello')).id, '1');
      expect(calls, 1);
      await expectLater(
        source.sendMessage(conversationId, 'x' * 10001),
        throwsArgumentError,
      );
      expect(calls, 1);
    },
  );
}
