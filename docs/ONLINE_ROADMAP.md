# Para Defteri: local-first cloud roadmap

Status: planning/baseline checks only; cloud features are not implemented.
Baseline: e635b80ce4bb32bb688cd5c8ae79023e980dc8d0.
Scope: phases 0-4 only. Groups and shared approvals remain out of scope.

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
- Add Google and email/password authentication plus password reset.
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
