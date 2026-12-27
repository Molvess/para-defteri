# Para Defteri: local-first cloud roadmap

Status (2026-12-27): phases 0-2 implemented, with the existing-install
signing gate still open; phases 3-4 partly implemented and live-tested.
Baseline: e635b80ce4bb32bb688cd5c8ae79023e980dc8d0.
Scope: phases 0-4 only. Groups and shared approvals remain out of scope.

## Current delivery status

| Phase | Status | Remaining gate |
| --- | --- | --- |
| 0 | Flutter, Dart, JDK and Android SDK installed; baseline tests passed; isolated test APK installed on a real device | Locate the existing install's signing key before an in-place production update |
| 1 | SQLite v3 journal and v4 activity log migration, stable IDs, atomic outbox and preservation tests committed | None for local schema |
| 2 | Email sign-in, confirmation callback, account binding, RLS and Brevo custom SMTP configured; live signup and Android callback passed | Live password-reset test |
| 3 | Retry on foreground/resume, guarded writes, full snapshot recovery and sync status implemented; two independent installations exchanged changes and an offline write drained after reconnection | Lost acknowledgement, in-flight edits and account switches covered by mock tests. Verify Android JobScheduler and real two-device conflicts on a test account |
| 4 | Revision restore and deletion recovery implemented; fresh-install person restore and cross-install revision restore passed | Production retention policy approval and live restore on a fresh device. Synthetic restore covers photo, bank account and reminder scheduling input |

### Cloud test build 1.1.9+11

The package remains `com.molvess.para_defteri_flutter.cloudrestore`. Android
backup and device transfer are excluded. Sign-out keeps local records. Login
does not clear pending deletions. Use an in-app export before uninstalling.

A conflicting snapshot is stored locally with its pending operation. The user
chooses a version in the account screen. Other pending records keep syncing.
Android requests a network-constrained periodic job every 30 minutes for a
signed-in owner. Timing depends on Android. Force-stop can suspend jobs until
the next launch. The job rechecks account ownership and uses the same journal.

Before rollout use a disposable test account and synthetic data only.
1. Verify password reset both from a cold start and with the account page open.
2. Change one record on two offline installations, reconnect, compare versions,
   choose a version and confirm both installations converge.
3. Close the test app with an offline edit, reconnect and verify the job sends
   it. Confirm that signing out stops uploads.
4. Restore to a blank installation after sign-in. Check photo, bank account and
   reminder delivery with Android notification and alarm permissions granted.
5. Confirm the retention and quota policy before enabling any pruning.

The Supabase project contains `ledger_items`, `ledger_operations`,
`ledger_history`, `apply_ledger_change`, and `get_ledger_snapshot`.
`docs/proposals/history_retention.sql` is **not applied**. The proposed policy
keeps 90 days and at most 1,000 history rows per account, then clears payloads
from tombstones older than 90 days. Until approved, history is unbounded and
storage use must be monitored. The current-item table is the source for a full
restore; the history table supplies revisions for recovery. A free Supabase plan
does not imply provider-managed point-in-time backups.

The Flutter app includes this project's public Supabase URL and publishable
key as defaults, so an ordinary APK build shows the account screen. They can
still be overridden with `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY` build
defines. Neither a service-role key nor a database password belongs in the
mobile app. Android debug builds use a debug signing key and cannot replace an
existing differently signed install without risking its local data. On the
connected Infinix X6870, the existing Flutter install and this workspace's
release APK had different certificate fingerprints. No in-place update was
attempted. A separate `cloudtest` package was installed alongside the original
for live checks. Production migration needs the original signing key, or an
explicit JSON export/import into a new package identity.
Google sign-in was removed from the Flutter UI and is not configured on the
Supabase project. Brevo Free SMTP is configured on the Supabase project with
the verified `auth.molvess.me` domain and the verified sender
`Para Defteri <no-reply@auth.molvess.me>`. Supabase email signup and email
confirmation are enabled, and `com.molvess.paradefteri://auth-callback/` is
allow-listed. Brevo reported all four DNS records matched and authenticated
the domain on 2026-12-03. The SMTP password is stored in Supabase, not this
repository. On 2026-12-04, a real signup on the isolated Android test package
completed. Supabase showed a confirmed email account and a subsequent sign-in.
Brevo's transactional log showed the confirmation message as sent, delivered,
opened, and clicked. The app displayed the signed-in account, so the Android
callback and session restoration worked. The user entered their own password;
it was not handled or stored in this repository.
See `docs/FREE_AUTH_OPTIONS.md` for the free-plan limits.

## Live device test, 2026-12-04

On an Infinix X6870 (Android 16), the isolated `cloudtest` package was
installed without changing the existing app. An empty test ledger was bound
to the confirmed account. A synthetic `CLOUD_TEST_20261204` person and 1 TL
receivable were added through the app. Supabase `ledger_items` contained both
records, and the app reported zero pending operations. The receivable was then
deleted through the app. Supabase `ledger_operations` contained revision 2 for
that debt and `ledger_items.deleted` became `true`; the app showed zero debts
and zero pending operations after sync. This checks upload, acknowledgement,
and deletion propagation on one device.

A second isolated `cloudrestore` package was installed with a fresh, empty
local database. After sign-in and explicit account binding it restored the
synthetic person, while the deleted debt stayed absent. A new synthetic 2 TL
receivable added in this second installation appeared in `cloudtest`. Deleting
it in `cloudtest` removed it from `cloudrestore`. The second installation then
restored that debt's first revision through the history screen. It reappeared
in both installations, proving that recovery creates a synced new version.
The 2 TL debt was deleted again through the app and disappeared from both
installations. Both ended with zero active debts. These checks use two isolated
app installations on one physical device; they do not cover concurrent edits,
interrupted transfer, or restoration of photo, IBAN, and reminder data.

For an offline retry check, Android's per-package network control denied only
the `cloudrestore` test app. A synthetic 3 TL receivable remained usable
locally, the account screen showed one pending operation and an actionable
network error, and no other app's network setting was changed. After restoring
the original network control state, a sync cleared the queue and the debt
appeared in `cloudtest`. The 3 TL debt was deleted through the app and both
installations again showed zero active debts. The test covered an offline
write, not a connection drop during an in-flight request.

The synthetic person remains in the isolated test ledgers because the current
person editor has no person-delete action. It has no IBAN, photo, or debt.
Do not treat this test ledger as a production migration. The original installed
app and its local data were not modified. Its signing certificate differs
from the key available in this workspace, so the new normal-package APK cannot
replace that installation without the original key.

## 0. Baseline
- Preserve existing uncommitted icon, .gitignore and gradlew changes.
- Establish a working Flutter/Dart and Android toolchain on this machine.
- Run existing tests and analysis before modifying application behavior.
- Use synthetic v1/v2 databases for migration tests; never upload real data for tests.
- Keep package ID and signing identity compatible with existing installations.

## 1. Local schema
- Add stable sync identifiers without changing existing debt identities.
- Add account ownership, revision, deletion marker and durable outbox.
- Write data and its outbox event in the same SQLite transaction.
- Preserve debt amounts, creation dates, people, photos, IBANs, reminders and settings.
- Test migration, rollback on failure, restart and repeated migration.

## 2. Authentication
- Keep offline local use available without an account.
- Add email/password authentication plus password reset; decide on any additional sign-in method separately.
- Require explicit confirmation before binding an existing local ledger to an account.
- Isolate cached data and pending operations by account; never send one account's queue as another.
- Enforce ownership using Supabase RLS; no service-role credentials in the application.

## 3. Synchronization
- Transfer existing records without deleting the local originals.
- Use idempotent operation IDs and server revisions; retry must not duplicate records.
- Pull changes using a durable cursor and handle deletion tombstones.
- Surface concurrent changes instead of silently overwriting conflicting amounts.
- Retry on launch/reconnection and best-effort background scheduling.
- Show last successful sync, pending operations and actionable errors.
- Test offline edits, interrupted transfer, two devices, account switch and restore.

## 4. Recovery
- Keep recoverable deletions and bounded revision history separate from current state.
- Restore as a new version so restoration propagates to other devices.
- Define snapshot frequency, retention, storage quota and failure reporting before deployment.
- Verify restore of records, photos, IBANs and reminder definitions on a fresh installation.
- Do not claim provider-managed backup coverage on a free plan.
