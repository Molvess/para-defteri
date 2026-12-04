# Para Defteri: local-first cloud roadmap

Status (2026-12-03): phases 0-1 implemented; phases 2-4 partly implemented.
Baseline: e635b80ce4bb32bb688cd5c8ae79023e980dc8d0.
Scope: phases 0-4 only. Groups and shared approvals remain out of scope.

## Current delivery status

| Phase | Status | Remaining gate |
| --- | --- | --- |
| 0 | Flutter, Dart, JDK and Android SDK installed; baseline tests passed | Verify installation on an existing device with its original signing key |
| 1 | SQLite v3 migration, stable IDs, atomic outbox and preservation tests committed | None for local schema |
| 2 | Email sign-in, confirmation callback, password reset UI, account binding, RLS and Brevo custom SMTP configured | Live signup, email delivery and Android callback test |
| 3 | Retry on foreground/resume, guarded writes, full snapshot recovery and sync status implemented | Two-device and interrupted-upload live test; closed-app background scheduling |
| 4 | Revision restore and deletion recovery implemented | Production retention policy approval; fresh-device photo/IBAN/reminder restore test |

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
repository. Delivery and callback still need a real signup on a device; the
Brevo transactional log had no sends when configuration was checked.
See `docs/FREE_AUTH_OPTIONS.md` for the free-plan limits.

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
