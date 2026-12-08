# Subscription access implementation report

**Assessment (29 November 2026): NOT production ready. No changes in this report
were deployed to production.** The public `admin` bucket still serves at least
one Mother Notes document without an entitlement check. Eleven of fourteen
Mother Notes asset references have no matching object in that bucket. Do not
apply the app cutover, remove public objects, or register new webhooks until the
missing sources and the gates below are resolved and separately approved.

## Scope and root cause

The app uses `public.modules` and its `published_modules` view for Mother Notes.
The prior read policy exposed module rows to every authenticated user; the UI
queried modules before checking `get_my_access()`. Module files were resolved to
`/storage/v1/object/public/admin/<path>`, so hiding database rows alone could
not protect attachments. The PayMongo webhook granted paid orders but did not
process refunds or disputes. The subscription aggregate could keep a revoked
purchase active or delay a separate valid prepaid term.

Billing plans identify time-limited subscriptions and an inactive lifetime
Mother Notes product. No authoritative paid designation was found for Question
Bank, Supplementals, Mock Boards, Pre Boards, chat, profile, progress, or study
tools. Their access is unchanged. Product ownership must confirm that scope
before rollout.

## Read-only production inventory

Observed in the `main PRODUCTION` Supabase SQL Editor on 29 November 2026.
Only SELECT queries and two unauthenticated HTTP HEAD requests were used;
no production records or settings were changed.

| Item | Observed |
| --- | ---: |
| `public.modules` rows, all published | 12 |
| File references, all relative `uploads/...` paths | 12 |
| Image references | 2 |
| File objects matching the referenced path in `admin` | 2 (modules 11, 13) |
| Image objects matching the referenced path in `admin` | 1 (module 13) |
| Unmatched file references | 10 (modules 1–10) |
| Unmatched image references | 1 (module 11) |
| Objects in public `admin` bucket, including unrelated content | 400 |
| Objects in public `avatars` bucket | 2 |
| Other buckets | `quiz`, `profile_pictures` (private) |
| Paid orders / subscription grants / lifetime entitlements | 0 / 0 / 0 |
| Pending orders / trial rows | 1 test-mode order / 1 trial |
| Recorded payment webhook events | 0 |

The referenced objects that match `admin` metadata total 412,954 bytes of
files and 77,991 bytes of images. An HTTP HEAD to a missing module 1 public URL
returned 400; the module 13 public URL returned 200 without authentication.
The ten unmatched file references may be missing, stored outside `admin`, or
need restoration from backup. The production inventory does not prove their
bytes are recoverable. A follow-up read-only basename search across all
Storage buckets and paths found no alternate object for any of the 11 missing
references. Because `admin` contains 397 objects not matched to
Mother Notes references, making that entire bucket private would affect other
features. The pre-cutover recovery and ownership of those 11 references are
hard deployment gates.

The exact filenames were also searched in local Documents, Downloads,
Desktop, OneDrive, and source folders. Connected Drive searches for Achievia,
Mother Notes, and an exact filename returned no files. These searches cannot
establish that no backup exists elsewhere. Run the read-only
`supabase/reconciliation/inventory_mother_notes_sources.sql` for a fresh
per-reference manifest at cutover time.

### Partial local backup, 29 November 2026

At the owner's request, the three referenced objects that still exist in the
public `admin` bucket were downloaded to
`C:\Users\PC\Documents\achievia-backups\2026-11-29_mother-notes` outside the
Git repository. The local `manifest.json` records all 14 references and
identifies the other 11 as missing. All three downloaded files were checked
against Storage metadata sizes and independently rechecked against their
manifest SHA-256 values: 490,945 bytes total (214,804-byte module 11 PDF,
198,150-byte module 13 DOCX, 77,991-byte module 13 image). This is a **partial
local asset backup**, not a database backup, an off-device copy, or evidence
that the 11 missing files are recoverable. No source was deleted or changed.

The production SQL Editor's read-only `select * from public.modules order by id`
returned 12 rows. Its CSV export was saved alongside the asset backup as
`modules_2026-11-29.csv` (2,818 bytes, SHA-256
`AC04681A5BB3A617EDEDABF4862DD05A3005DC10927E44F304EDF899A3BA0119`).
The downloaded CSV was parsed again and confirmed to contain 12 rows and the
module file/image reference columns. Keep it restricted because it is a
production data export. It does not include the billing tables, database
functions, policies, or Storage file bytes and is not a restorable database dump.

The production Database > Backups dashboard shows seven **physical** restore
points from 22–28 November 2026 UTC; the latest is 28 November at 16:54:26
UTC (29 November 00:54:26 PHT). These are not downloadable logical dumps in
the dashboard, and Supabase states that Storage file bytes are excluded.
No local database URL/password was available to run `supabase db dump`; no
restore was performed. See [Supabase Database Backups](https://supabase.com/docs/guides/platform/backups).

## Implemented locally

* `20261129110000_mother_notes_access.sql`: entitlement helper and restrictive
  SELECT policy on `modules`, including direct table and security-invoker view
  reads. It grants current paid terms, current trials, verified lifetime owners,
  and active staff.
* `20261129120000_mother_notes_private_assets.sql`: private `mother-notes`
  bucket, server-owned module-to-object mapping with SHA-256 and byte count,
  restrictive Storage SELECT policy, and authenticated path lookup that checks
  the same entitlement. The mapping is empty until verified copies exist.
* `inventory_mother_notes_sources.sql` produces a read-only per-reference
  source manifest. `verify_mother_notes_copies.py` compares recovered source
  bytes with staged private copies using SHA-256, size, path-safety and
  expected-count checks. It never contacts production or copies files.
* `20261129130000_payment_revocations.sql`: per-payment revocation ledger,
  service-role-only atomic webhook RPC, active access derived from non-reversed
  paid grants, profile-status gate, renewal rebalancing, and trial eligibility
  after a reversal. A reversal arriving before its paid event still denies
  access when the paid event later arrives. Duplicate event IDs are no-ops.
* `mother-notes-asset` Edge Function: POST verifies the user's JWT and
  entitlement before issuing a 60-second HMAC-signed URL. GET and HEAD verify
  that token and **recheck current entitlement** before serving an object from
  private Storage. Responses use `Cache-Control: private, no-store`.
  `MOTHER_NOTES_SIGNING_SECRET` must be set to a fresh random value of at least
  32 characters on the server. Deploy this function with `--no-verify-jwt` so
  browser GET/HEAD reaches its HMAC validator; POST validates JWT in code.
* The Flutter Mother Notes screen waits for authorization, displays a paywall,
  requests protected file and image URLs, refreshes on resume/expiry and every
  30 seconds while open, and clears module and image URL caches after denial.
  The PDF viewer requests a new authorized URL when Retry is pressed, so a
  previously expired 60-second link is not reused. The periodic access timer
  now remains active alongside the expiry timer and is cancelled on disposal.
  The server-side gate remains authoritative if the app has stale state.
* The verified PayMongo webhook now dispatches successful refunds and dispute
  creation to the revocation RPC. Pending/failed refunds do not revoke access.
  The signature timestamp tolerance defaults to 300 seconds and cannot be
  disabled by configuration. PayMongo's documented event types are
  `payment.refund.updated`, `payment.refunded`, and `dispute.created`.
  The webhook rejects bodies larger than 1 MiB while streaming the raw
  payload, before JSON parsing or signature work, to bound unauthenticated
  request memory use. Invalid UTF-8 bodies are rejected before verification.

Supabase documents that its ordinary Storage signed URLs can remain usable
from CDN cache after token expiry. The Edge Function proxy is necessary for
the strict expiry/revocation requirement; a plain Storage signed URL is not
sufficient. See [Smart CDN](https://supabase.com/docs/guides/storage/cdn/smart-cdn)
and [Storage access control](https://supabase.com/docs/guides/storage/security/access-control).
PayMongo event formats are documented in
[Webhook events](https://docs.paymongo.com/docs/developer-tools-webhooks-events).

## Verification observed

| Check | Result |
| --- | --- |
| `python scripts/test_paymongo_payments.py` | 21 checks passed in a disposable network-isolated PostgreSQL container, including RLS, trials, lifetime access, direct Storage SELECT denial, full refund, queued valid purchase, early dispute, duplicate event, disabled account, lifetime revocation, and cross-account RPC denial |
| `python -m unittest scripts/test_verify_mother_notes_copies.py` | 3 passed: identical copy, mismatch/incomplete inventory, and path traversal denial |
| `node --test supabase/functions/tests/*.test.ts` | 24 passed, including HMAC expiry/tampering, signed refund routing, invalid signature and paid webhook checks |
| `node --check` on new Edge Function and token helper | Passed syntax checks |
| Focused `flutter test test/presentation/screens/reviewer/mother_notes_access_test.dart` | 2 passed, including a revocation while the screen remains open |
| Focused `dart analyze` on modified billing entity, Mother Notes/PDF screens, and test | No issues |
| Full `dart analyze` | Exit 0 with four info-level brace lints in unrelated birthday/address files |
| Full `flutter test` | 995 passed, 2 skipped, 0 failed after updating the existing birthday picker tests to tap the calendar button used by the editable field |
| `flutter build apk --release` | Passed; produced a 92.2 MB APK. Gradle warned that `integration_test` requests NDK 28.2 while the project uses NDK 27.0. |

The PostgreSQL fixture is a real database with RLS, not a production clone.
The token tests exercise the signing code, not a deployed HTTP server. No
live endpoint, actual private-bucket download, expired proxy URL over HTTP,
PayMongo refund delivery, full payment-to-unlock flow, or production backup
restore has been verified. The APK build confirms compilation, not runtime
correctness or Play Store readiness.
An isolated local Supabase project was initialized outside the repository,
but the full stack could not start within this verification run because its
new Docker images downloaded too slowly; the pull was stopped before any
test containers were created. It provides no HTTP integration evidence.

## Files changed for this work

* Database: `supabase/migrations/20261129110000_mother_notes_access.sql`,
  `20261129120000_mother_notes_private_assets.sql`,
  `20261129130000_payment_revocations.sql`, and
  `supabase/reconciliation/inventory_mother_notes_sources.sql`,
  `supabase/reconciliation/verify_mother_notes_cutover.sql`.
* Edge Functions: `supabase/functions/mother-notes-asset/index.ts`,
  `supabase/functions/_shared/mother_notes_token.ts`,
  `supabase/functions/_shared/paymongo.ts`,
  `supabase/functions/_shared/config.ts`, and
  `supabase/functions/paymongo-webhook/index.ts`.
* App: `lib/presentation/screens/screen_contents/contents/mother_notes_content.dart`,
  `lib/presentation/screens/screen_contents/contents/module_pdf_preview_screen.dart`,
  and `lib/domain/entities/api/billing/billing_entities.dart`.
* Verification: `scripts/test_paymongo_payments.py`,
  `scripts/verify_mother_notes_copies.py`,
  `scripts/test_verify_mother_notes_copies.py`,
  `supabase/functions/tests/paymongo.test.ts`,
  `supabase/functions/tests/mother_notes_token.test.ts`, and
  `test/presentation/screens/reviewer/mother_notes_access_test.dart`.
  The pre-existing `test/presentation/widgets/forms/birthday_field_test.dart`
  now targets the calendar button used by the current editable birthday field.
* Documentation: this report and `docs/PAYMONGO_SETUP.md`.

The working tree contains numerous unrelated pre-existing changes; they were
not reset, staged, or pushed by this task.

## Known unresolved security and compatibility issues

1. The public Mother Notes source objects remain accessible by direct URL.
   Their removal and CDN invalidation require production Storage writes and
   separate approval. Previously downloaded copies cannot be revoked.
2. Ten file references and one image reference lack matching `admin` objects.
   Do not insert a mapping or cut over a module without recovering and hashing
   its actual bytes. The module 1 URL returned 400 in a direct check.
3. The PayMongo test webhook is currently registered only for paid/failed
   events. Registering refund/dispute events is an external production change
   requiring separate approval. A live-mode webhook has not been verified.
4. PayMongo's dispute example omits `payment_id`. Such an event is recorded
   as `unresolved_reversal` and needs immediate reconciliation; it cannot
   safely revoke a specific purchase automatically. Partial refunds are also
   flagged for review rather than revoking a full-price term. Dispute-win
   restoration, administrative revocation, and a definitive partial-refund
   policy are not implemented.
   The current lifetime entitlement table permits one row per user/kind, so
   repurchasing after a lifetime refund also needs a policy and schema change.
5. Existing old app builds still use public `admin` URLs. Removing those URLs
   before clients update breaks them; leaving them up retains the bypass.
   A minimum-version/forced-update plan is required for a no-gap cutover.
6. The Edge Function proxy and object download path still need integration
   tests against a real Supabase Storage stack, including `no-store` behavior,
   expired URLs, and revoked access while a signed URL is held.
   Each issued URL is a bearer credential for at most 60 seconds; someone who
   receives it can use it while the original account is still entitled. Avoid
   logging or sharing these URLs. The proxy rechecks that account on each GET.
7. Subscription records may have legacy/non-PayMongo origins in future. The
   production snapshot currently has zero grants or subscriptions; any later
   migration must reconcile such records before deriving access from grants.

## Backup, migration, and rollback checklist

**All production writes below require separate approval.** Treat this as a
prepared runbook, not evidence that the migration has happened.

1. Re-run a read-only module/object inventory at cutover time. Export a
   restricted manifest of all 12 module IDs, 14 source references, object IDs,
   sizes, ETags, and SHA-256 hashes. Recover the 11 unmatched references from
   backups or the uploader's original files. Resolve any changed module rows.
2. Take an encrypted database backup of billing tables, trials, `modules`,
   views, functions, policies, and Storage metadata. Download and hash all
   14 source bytes plus any related versions to encrypted offline backup.
   Verify a restore into an isolated test project and compare counts/hashes.
3. Rehearse migrations `20261129110000`, `20261129120000`, and
   `20261129130000` on that restored project. Check the existing `modules`
   columns, Storage policies, profiles, and the deployed trial migration.
   Exercise subscribed, trial, lifetime, free, expired, suspended, and
   cross-account access with real Storage HTTP requests.
4. In production, stage the private bucket and copy verified objects via the
   **Storage API**, using new private paths and low browser `cacheControl`.
   Never delete Storage objects by SQL. Compare downloaded source and target
   SHA-256/byte counts before inserting each mapping row. Require 12 file and
   2 image mappings, all pointing to existing private objects, before app
   cutover. Export the inventory query as CSV and run
   `python scripts/verify_mother_notes_copies.py inventory.csv sources private manifest.json --expected-count 14`
   against separately downloaded source and staged private copies. Run
   `supabase/reconciliation/verify_mother_notes_cutover.sql`.
5. Set `MOTHER_NOTES_SIGNING_SECRET` in Edge Function secrets, deploy the
   proxy function, and test authenticated POST, proxy HEAD/GET, expired token,
   revoked account, free account, and direct Storage API denial. Register
   only verified PayMongo event types and confirm a signed test-mode delivery.
6. Roll out the compatible Flutter build with an enforced minimum version for
   old clients. Verify real subscribed/trial file and image access and payment
   status refresh. Only then retire the 14 old public Mother Notes objects via
   Storage API and purge/observe CDN invalidation. Verify every previously
   exposed public URL returns a denial from multiple networks; repeat after
   the former cache TTL. Do not change the public `admin` bucket itself.
7. Monitor denied asset requests, unresolved reversals, webhook retries,
   checksum mismatches, missing mappings, and subscriber support reports.
   Reconcile PayMongo payment/refund/dispute state periodically because missed
   webhook deliveries may not be replayed automatically.

For rollback, retain verified private copies and encrypted backups. Revert the
new app and Edge Function only while old public sources still exist; after
public retirement, restoring an old app reopens the security issue or breaks
downloads. Prefer a forward fix while preserving the RLS gate. Restore source
bytes only into private Storage and restore mapping rows from the manifest.
Never drop the restrictive Mother Notes policies or re-publicize the source
objects as a routine rollback. Verify a rollback in the isolated project first.

**Production readiness decision:** blocked by missing source assets, active
public URLs, unregistered reversal events, no end-to-end Storage/payment
verification, and the absence of a verified backup/restore rehearsal. No production
write, deployment, Git push, or payment transaction was performed for this
implementation.
