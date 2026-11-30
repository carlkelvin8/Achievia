# Messaging investigation and validation — November 8, 2026

## Status and scope

Implemented and validated locally in the existing Flutter/Riverpod, GetIt,
repository/use-case, and Supabase architecture. No messaging dependencies, new
push provider, state-management replacement, or UI redesign were introduced.
The working tree already contained a substantial messaging repair documented in
`MESSAGING_FIX_2026-11-07.md`. This investigation inspected that repair, added
failing regressions for remaining defects, and extended it. Existing unrelated
signup, birthday, address, auth, and emulator-smoke-test changes were preserved.

**Hosted production readiness is not certified.** No migration was deployed, no
changes were pushed, and two real hosted Auth users were not exercised. See the
deployment and integration requirements below.

## Verified architecture and root causes

The actual tables are `chat_conversations`, `chat_members`, and `chat_messages`.
Conversation and sender IDs are UUID foreign keys; membership has the composite
primary key `(conversation_id, profile_id)`. Messages are fetched using the
conversation's actual `id`. The inspected mapping is correct.

Persisted delivery uses **Postgres Changes**, with private Broadcast only for
ephemeral typing. The committed baseline subscribed only while a thread was
open. The current account-wide inbox is kept alive above the router by
`ChatNotificationHost`. There is no chat FCM or operating-system push integration
in the inspected Flutter dependencies.

| Symptom | Verified code-level causes |
| --- | --- |
| Missing notifications/unread indicators | The committed baseline cached the conversation FutureProvider without an account-wide event listener, never read or advanced `chat_members.last_read_at`, and rendered no unread badges. The pending repair supplies these pieces. Its trailing debounce still allowed continuous events to postpone unread refresh indefinitely; a failed refresh also discarded a confirmed badge. Both remaining defects were reproduced in tests before correction. |
| Delayed or missed delivery | The committed baseline had an initial-fetch/socket-join gap and no rejoin reconciliation. Sending awaited an unrelated typing operation. The pending repair addressed these; remaining defects included ignored `timedOut` events with a null error, full-history polling every 30 seconds even on a healthy thread, and immediate per-message preview invalidation that bypassed inbox coalescing. |
| False “No messages yet” | The committed history query limited results to 100, and loading/error/empty state lacked a successful-history boundary. The pending repair adds membership checks, stable keyset pagination, and separate history states. The inbox still treated a missing denormalized preview as proof of empty history; that label now says “Open conversation.” An actual hosted RLS/schema cause for a particular inaccessible conversation has not been reproduced. |
| Incorrect read state | The pending screen acknowledged the newest state entry while the user was scrolled into older history. A widget regression reproduced this. Local PostgreSQL also reproduced unread loss when two messages shared a timestamp. The timestamp-only read boundary could not distinguish them. |

The existing `is_chat_member` helper is a security-definer membership check used
by participant-only SELECT and sender/member INSERT policies. The hardening
migration revokes direct conversation/membership writes, uses a server message
timestamp trigger, and maintains previews with a privileged trigger. Message
UPDATE/DELETE have no client-allowing policies in the inspected schema. RLS was
not disabled or relaxed.

## Final implementation and invariants

- Existing history loads verify membership, page past the API row cap using
  `(created_at, id)`, and merge socket/history responses by persisted message ID.
  Successful empty history, loading, and failure remain distinct. Wrong-thread
  events and stale load generations cannot replace another thread's state.
- Rejoins request persisted catch-up. Multiple synchronization requests during
  an in-flight history fetch queue one additional snapshot instead of starting
  overlapping full loads. Healthy thread subscriptions do not poll their entire
  history. Degraded subscriptions retain the 30-second fallback.
- Subscription status handling now reports timeout/closed/error states even
  when the SDK supplies no error object. The installed SDK already retries
  transient channel/socket failures; no second retry/realtime architecture was
  added. Signed-out thread and typing subscriptions fail as streams without
  synchronously crashing notifier construction or opening channels.
- Inbox refreshes coalesce within a bounded 80 ms window without resetting that
  window on every event. Incoming thread events rely on that shared coordinator
  for preview refreshes. Persisted unread totals exclude the sender.
- Navigation and conversation rows use one displayed unread snapshot. Confirmed
  counts survive transient refresh failures; snapshots are tagged with their
  account ID so a switch/sign-out cannot display the previous account's counts.
  Active-chat notification suppression also resets with the account.
- Read receipts require a foreground, current route, successful history, and
  the latest end of the reversed message list. Scrolling away leaves subsequent
  arrivals unread; returning acknowledges the displayed boundary. Failed
  receipts retry without pretending success. Conversation/account generations
  reject completions from an old mounted thread.
- The existing stable client send ID is retained across an ambiguous failed
  send/retry. Insert-conflict recovery reads the exact owned row and verifies its
  body. HTTP responses and realtime echoes deduplicate by that ID. The composer
  preserves a newer draft while an earlier send is in flight. Messages are shown
  after persistence/event confirmation; no unacknowledged send is displayed as a
  successful delivery.
- Typing reuses the open thread's private channel instead of allocating and
  removing channels for each typing transition. Cancellation releases its map
  entry, removes the channel, and completes without waiting on its own stream's
  close operation. Events from cancelled/previous-account channels are ignored.

## Database changes and deployment prerequisites

The existing uncommitted migration
`supabase/migrations/20261107000000_chat_unread_and_realtime.sql` provides the
restricted unread/read RPCs and registers chat tables in an existing
`supabase_realtime` publication. The new forward companion
`supabase/migrations/20261108000000_chat_read_cursor.sql`:

1. Adds nullable `chat_members.last_read_message_id` without deleting records.
2. Advances read receipts monotonically by the server `(created_at, id)` tuple.
3. Preserves legacy timestamp-only read boundaries and existing RPC signatures.
4. Adds `(conversation_id, created_at, id)` to support stable history ordering.
5. Retains participant checks, authenticated-only RPC access, invoker RLS for
   counts, and the definer receipt's restriction to `auth.uid()` membership.

The cursor deliberately has no message FK: a later message deletion must not
erase a persisted read boundary. The migration has a five-second lock acquisition
timeout. Normal CREATE INDEX holds a write-blocking lock during construction;
measure staging volume and select an appropriate deployment window or reviewed
concurrent index rollout before applying it to a large hosted table.

Run `supabase/reconciliation/verify_chat_messaging.sql` using a read-only SQL
connection to the intended project. It reports RLS, policies, grants, RPCs,
publication membership, message triggers, indexes, and the cursor column without
reading message bodies. Check actual schema drift before applying the two
reviewed migrations in order. Do not blindly push all pending migrations.

An anonymous public-key probe of the configured project's two read-state RPCs
returned HTTP 404 / `PGRST202`. That does **not** establish authenticated RPC
availability or deployment status; privileged/authenticated inspection is still
required. No hosted publication, policy, or query-plan correctness is claimed.

Postgres Changes requires publication registration and appropriate row access;
see the [official Supabase documentation](https://supabase.com/docs/guides/realtime/postgres-changes).
Broadcast typing authorization uses the separate
[Realtime authorization policies](https://supabase.com/docs/guides/realtime/authorization).

## Executed validation

| Check | Actual result |
| --- | --- |
| Focused messaging/account Flutter suite | **61 passed**. Includes datasource contracts, DTOs, thread/provider races, 40 rapid mixed-sender events, ID deduplication, initial/rejoin overlap, history beyond the API cap, account changes, stream cleanup, badges/notices, scroll-aware receipts, stale mounted-thread receipts, and receipt retry. |
| Isolated PostgreSQL harness | **17 scenarios passed** using the existing temporary PGlite runtime. Tests both authenticated role identities plus an outsider, migration reapplication, history persistence, unread/read synchronization, equal timestamps, legacy boundaries, sender spoof denial, UPDATE/DELETE denial, anonymous RPC denial, publication entries, server timestamps, and index usability. These are simulated SQL Auth contexts, not hosted Auth sessions or actual WAL delivery. |
| Targeted Dart analysis | **No issues found** in messaging source and tests, including the opt-in live test. |
| Full `flutter analyze --no-pub` | Completed with **4 informational brace-style findings** in existing birthday/address widgets; command exits nonzero. No new messaging findings. |
| Full `flutter test --no-pub` | **988 passed, 2 skipped, 3 failed**. Failures are the same pre-existing birthday calendar opening/maximum-date/cancellation tests. They tap the editable field while the current widget opens its calendar from the calendar icon. No unrelated test/widget changes were made. |
| Debug Android build | `flutter build apk --debug --no-pub` **succeeded**. The pre-existing integration-test dependency emits an NDK-version warning (28.2 requested, 27.0 configured); it did not fail this build. |
| Emulator startup | Updated APK installed and cold-launched successfully on `emulator-5554`; Supabase initialization completed with a signed-out session. This verifies startup, not authenticated messaging. |

Logs are in `qa-artifacts/messaging-focused-20261108.log`,
`chat-db-20261108.log`, `messaging-targeted-analyze-20261108.log`,
`messaging-analyze-20261108.log`, `messaging-full-tests-20261108.log`, and
`messaging-build-20261108.log`.

Reproduce focused checks from the repository root:

```powershell
flutter test --no-pub test/data/chat_remote_datasource_test.dart test/data/chat_realtime_lifecycle_test.dart test/data/models/chat test/presentation/provider/chat test/presentation/provider/auth/account_scope_test.dart test/presentation/widgets/chat_messaging_test.dart test/supabase/chat_migration_test.dart
$env:NODE_PATH = Join-Path $env:TEMP 'achievia-chat-db-tests/node_modules'
node scripts/test_chat_delivery_pglite.mjs
```

The database command requires the optional existing `@electric-sql/pglite`
runtime in that directory; it is not an application dependency. Docker's Linux
engine was unavailable in this environment.

## Hosted two-user integration and remaining limitations

`test/live/chat_delivery_live_test.dart` is an opt-in test using two real
`SupabaseClient` Auth sessions and the actual datasource. It checks single,
rapid, and simultaneous sends; realtime arrival; persisted history; unread
counts; receipts; transport disconnection/rejoin catch-up; and reopening. It
leaves clearly tagged QA messages in the dedicated test conversation and does
not run migrations, create users, delete history, or use a service-role key.

Provide these environment variables for dedicated staging accounts:

```text
RUN_LIVE_CHAT_TESTS=1
CHAT_TEST_URL
CHAT_TEST_ANON_KEY
CHAT_TEST_A_EMAIL
CHAT_TEST_A_PASSWORD
CHAT_TEST_B_EMAIL
CHAT_TEST_B_PASSWORD
```

Then run `flutter test --no-pub test/live/chat_delivery_live_test.dart`.
Use an isolated test pair without other concurrent traffic so unread assertions
have an unambiguous boundary. Its transport fault injection is a controlled SDK
disconnect/reconnect, not an emulator airplane-mode or physical-network test.

**This live test was skipped**, not passed. `lib/const.dart` contains the public
project configuration, not account credentials. No Achievia seeders or test
credential environment variables were found; the requested seeder location is
still needed. Hosted outsider-RLS checks also require a real third account or
the read-only database audit connection. Foreground two-device visual behavior,
actual delivery latency, hosted RLS/publication configuration, real physical
network interruption, and release-mode deployment remain unverified.

Notifications here are foreground in-app notices and persisted unread badges.
Supabase Realtime alone is not operating-system push delivery for a terminated
app. Pending-send IDs and recent history remain in memory; this does not add a
durable offline outbox. Very large histories still load fully in paged requests;
the existing scrolling behavior was retained, without introducing a new windowed
history UI.
