# Achievia messaging repair — November 7, 2026

Implemented directly in the Flutter/Riverpod application and its existing Supabase data/repository/use-case layers. No application dependencies were added. Unrelated working-tree changes were preserved, including the existing edits to signup, birthday/address fields, and auth forms. Two chat files already contained partial history/empty-state fixes; those were retained and extended.

## Findings and root causes

1. **No inbox-wide realtime flow.** Only an open thread subscribed to `chat_messages` INSERT events. `chatConversationsProvider` was a cached FutureProvider, so incoming messages on other routes did not refresh the inbox or notify the user. The navigation/list had no unread badge state or rendering.
2. **No persisted read/unread implementation.** `chat_members.last_read_at` existed, but the application neither advanced it nor queried unread totals. A direct client update would also conflict with the existing hardening migration that revokes membership writes. New restricted RPCs handle this without restoring broad update privileges.
3. **No subscription/reconnection reconciliation.** The initial HTTP fetch and socket join were independent. A message between them, or while disconnected, could be missed indefinitely. Channel subscribe errors were not reported and successful rejoins did not fetch missed history.
4. **History and empty-state weaknesses.** The committed history query had a 100-message limit. An existing local change had removed it, but a single PostgREST response is still subject to the server row cap. The committed renderer also showed its empty label after failed loads; the local file already had a partial error guard. Neither successful-history completion nor explicit membership denial was represented. A denied RLS SELECT can return an empty list, which must not be interpreted as an authorized empty conversation. Thread state was also absent from the existing account-reset flow.
5. **Async and retry risks.** Concurrent loads could apply stale completion/error state. A response lost after a committed insert could lead to a second persisted message when retried with a new server-generated ID. Sending also waited for an unrelated ephemeral typing broadcast.

The existing conversation ID mapping was correct in the inspected code; it was not replaced. These are verified code-level defects. The exact hosted cause of any particular existing conversation appearing empty has **not** been reproduced with authenticated production users, so a deployed schema/RLS/data mismatch cannot be ruled out.

## Implemented behavior

- One authenticated, account-scoped inbox channel listens for authorized inserts, conversation preview changes, and the current user's membership/read-state changes. An application-level host keeps it active across routes and displays deduplicated foreground notices.
- Conversation rows and navigation use the same authoritative SQL unread totals. Sender-owned messages are excluded. Counts are reconciled after socket joins, read events, foreground resume, and with a 30-second fallback. Bursts are coalesced before refreshing totals and previews.
- The existing thread subscription immediately merges inserts by message ID. Successful joins/rejoins and the fallback timer request a fresh history load, including for an empty thread recovering from a failed fetch. Channel names are unique and subscriptions/timers are cancelled on disposal.
- History explicitly verifies current-user membership, pages by `(created_at, id)` in ascending order until exhausted, and rejects results if authentication changes during loading. It uses a stable ID tie-breaker for equal timestamps.
- History loading, failed loading, and successfully loaded empty history are distinct. Live messages and loaded history merge without duplication. Older load generations and disposed/account-reset operations cannot overwrite current state.
- The last 20 visited histories are cached in memory while thread subscriptions are disposed; caches and thread families are cleared on account changes. A full app restart loads saved history from the database.
- A visible foreground thread acknowledges the last successfully loaded/displayed message by **message ID**, never by the client clock. A covered route does not acknowledge incoming messages. Failed receipts retain unread state and retry. SQL moves `last_read_at` forward monotonically to that message's server timestamp, so a later incoming message stays unread.
- A pending send uses a secure UUID v4 and retains that ID for an in-thread retry of the same draft. On a duplicate-key response, the datasource retrieves that exact owned conversation/message row and verifies the body. Successful sends still require only one insert request. A new draft typed during a send is preserved. Typing broadcasts no longer delay persistence.
- Existing member-only SELECT/INSERT RLS remains in force. The read RPC checks membership and message/conversation identity; it can update only the authenticated user's read cursor. Anonymous execution and direct membership updates remain forbidden.

## Modified files

Paths are relative to the repository root.

| File | Purpose |
| --- | --- |
| `lib/data/data_source/chat/chat_remote_datasource.dart` | Membership-aware paginated history, global inbox events, reconnect/fallback callbacks, unread/read RPC calls, retry-safe inserts, channel cleanup. |
| `lib/domain/repository/chat/chat_repository.dart` | Repository contracts for inbox events, unread counts, receipts, synchronization callbacks, and optional send IDs. |
| `lib/data/repositoryImpl/chat/chat_repository_impl.dart` | Forward new operations through existing DTO/entity mapping. |
| `lib/domain/use_cases/chat/chat_use_case.dart` | Expose the same operations through the established use-case layer. |
| `lib/presentation/provider/chat/chat_provider.dart` | Successful-history state, stable deduplicated merging, stale-response protection, private history cache, retry IDs, nonblocking typing. |
| `lib/presentation/provider/chat/chat_inbox_provider.dart` | Account-scoped inbox coordinator, event deduplication, unread sources, and visible-chat state. |
| `lib/presentation/provider/auth/account_scope.dart` | Clear thread state and history caches on account changes. |
| `lib/presentation/screens/main/chat_thread_screen.dart` | Render confirmed loading/empty/error states, observe auth context, send visible-thread receipts, retry receipt failures, and handle resume/disposal. |
| `lib/presentation/screens/main/main_screen.dart` | Connect the shared unread total to messaging navigation. |
| `lib/presentation/widgets/navigation/bottom_nav_bar.dart` | Render the messaging badge with the existing Material/design styling. |
| `lib/presentation/widgets/list_items/message_list_item.dart` | Render per-conversation badges and unread highlighting. |
| `lib/presentation/widgets/chat/chat_notification_host.dart` | Keep notifications active above the router, suppress active-thread notices, reconcile on resume. |
| `lib/main.dart` | Mount the notification host and its scaffold messenger. |
| `supabase/migrations/20261107000000_chat_unread_and_realtime.sql` | Restricted unread/read functions and publication registration for the three existing chat tables. |
| `test/data/chat_remote_datasource_test.dart` | History pagination/auth checks, unread/read HTTP contracts, insert-conflict recovery, successful-send behavior. |
| `test/presentation/provider/chat/chat_delivery_test.dart` | Delivery/history races, thread switching, reconnects, duplicate prevention, retry IDs, cache/account reset, and global unread synchronization. |
| `test/presentation/widgets/chat_messaging_test.dart` | Visible history/loading/empty/error rendering, covered-route receipts, navigation/list indicators, foreground notices. |
| `test/presentation/provider/chat/chat_safety_test.dart` | Adapt existing safety fake signatures; retain block/report coverage. |
| `test/presentation/provider/chat/chat_typing_expiry_test.dart` | Adapt existing typing fake signature; retain expiry coverage. |
| `scripts/test_chat_delivery_pglite.mjs` | Isolated PostgreSQL execution of existing chat DDL/security plus the new migration and authorization/read-state assertions. |
| `docs/MESSAGING_FIX_2026-11-07.md` | Findings, file inventory, validation, and rollout requirements. |

## Validation

**47 focused Flutter tests passed** across chat datasource/DTO, thread state/safety/typing/delivery, widget, and migration suites. The history tests include 1,050 saved messages under a simulated smaller server page cap.

**12 PostgreSQL scenarios passed** using isolated PGlite PostgreSQL, including applying the migration twice, persistence, unread exclusion for senders, idempotent/monotonic receipts, concurrent-new-message read boundaries, message/conversation mismatch rejection, duplicate insert rejection, outsider RLS denial, anonymous RPC denial, membership-write denial, and realtime publication registration. PGlite was installed only in a temporary test-runtime directory; the application manifest and lockfile were not changed. Docker was unavailable.

**Full Flutter suite:** 974 passed, 1 skipped, 3 failures in the existing `test/presentation/widgets/forms/birthday_field_test.dart` tests: date-picker opening, maximum birthday, and cancellation. These files already had unrelated local modifications and were not changed as part of this repair. The full-suite run preceded two additional passing messaging tests (long-history pagination and actual account-reset flow).

**Static checks:** messaging source/tests pass targeted analysis. Full-project analysis retains four informational brace-style findings in the existing birthday/address widgets; no messaging findings remain. `git diff --check` passes.

**Android smoke test:** the updated debug APK built, installed, and launched successfully on `Achievia_Pixel_9` / `emulator-5554`. Supabase initialized successfully. The emulator is signed out, so this is a startup/build check rather than a two-account messaging test.

| Requested scenario | Evidence / limitation |
| --- | --- |
| A sends to online B immediately | Provider event delivery and PostgreSQL persistence/read access pass separately; live hosted two-client timing remains unverified. |
| B sees unread indicator | Provider totals and actual navigation/list badge widget tests pass. |
| Opening displays saved history | Provider/widget/HTTP tests pass; local SQL persistence passes. |
| Reading updates indicators | Receipt SQL, shared count refresh, and badge-clear widget tests pass. |
| Conversation switching stays isolated | Delayed-response and wrong-conversation-event tests pass; histories remain cached. |
| Refresh preserves history | New provider-container reload and repeated SQL reads pass; real browser refresh not exercised. |
| Empty conversation says No messages yet | Widget test passes only after a successful empty fetch; failures show retry instead. |
| Reconnect synchronizes missed messages | Rejoin-callback/provider catch-up tests pass, including recovery to an empty chat. Actual hosted socket interruption remains unverified. |
| No duplicate messages/notices/counts | Realtime/HTTP merge, double-send guard, retry-ID/conflict recovery, event deduplication, SQL PK, and authoritative count tests pass. |
| Outsiders cannot access conversations | PostgreSQL RLS/RPC denial and datasource membership-denial tests pass. Hosted deployed policies remain to be checked. |

Reproduce the Flutter checks with:

```powershell
flutter test --no-pub test/data/chat_remote_datasource_test.dart test/data/models/chat test/presentation/provider/chat test/presentation/widgets/chat_messaging_test.dart test/supabase/chat_migration_test.dart
```

The PostgreSQL script uses the existing optional `@electric-sql/pglite` testing approach. In this session it was run with `NODE_PATH` pointing at `%TEMP%/achievia-chat-db-tests/node_modules`, followed by `node scripts/test_chat_delivery_pglite.mjs`.

## Hosted rollout and remaining limits

The new SQL migration has **not** been applied to hosted Supabase. Deploy it after checking that the target has the existing chat tables, membership helper, member-only RLS, and server-side message timestamp/preview triggers from the existing architecture. Review schema drift before deployment; do not blindly replay historical migrations or push unrelated pending migrations. The new client expects `get_chat_unread_counts()` and `mark_chat_read(uuid, uuid)` to exist.

Verify that the `supabase_realtime` publication exists and includes `chat_messages`, `chat_members`, and `chat_conversations`; the migration registers missing tables when the publication exists. Realtime must be enabled/running in the hosted project. No RLS policy should be weakened to make events work.

After deployment, use two authenticated test accounts to exercise live A-to-B delivery on separate clients, cross-page notices, read clearing on both devices, a real network interruption/rejoin, full app refresh, and an unrelated third account. Production delivery latency, hosted schema/policy correctness, and actual multi-device behavior are not claimed as verified by the local tests.

Notices implemented here are **foreground in-app notifications**. OS push delivery while the application is closed/backgrounded would require push infrastructure that this repository's chat flow does not currently provide. Pending-send IDs and history caches are in memory; this change does not add a durable offline outbox across process restarts.
