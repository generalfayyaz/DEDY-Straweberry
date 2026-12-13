# Database Audit and Fix Report

**Scope:** `supabase/migrations/20261212000000_initial_database_foundation.sql`

> **Historical test record:** The reset mentioned below was performed on the local development database at the time of this report. It is not a recommended release-validation step and must not be repeated against a database with records.

**Status:** The migration and catalog audit passed in the full local Supabase stack on PostgreSQL 17. No hosted Supabase project was accessed.

## Problems discovered

| Severity | Problem | Result |
|---|---|---|
| Critical | `complete_farmer_payment_reversal()` referenced undeclared variables. | Fixed by declaring the retry/idempotency variables and allocation-lock variables. |
| Critical | SECURITY DEFINER mutation functions could be blocked by RLS/audit trigger writes. | Fixed by making `dsm_function_owner` the table owner, forcing RLS, granting that NOLOGIN role one explicit full-policy, and not granting it `BYPASSRLS`. |
| Critical | Ownership transfer failed because the migration role lacked membership in `dsm_function_owner`. | Fixed by granting the owner role to dynamic `current_user` before ownership transfers, with NOINHERIT/non-privileged owner attributes preserved. |
| Critical | Supabase rejected ownership transfer because `dsm_function_owner` lacked CREATE on `public`/`private`. | Fixed by granting only USAGE/CREATE on those two schemas to the dedicated NOLOGIN owner role. |
| High | Harvest correction could race with concurrent payment completion. | Fixed by taking the stock lock and rechecking completed allocations after the harvest row lock. |
| High | `void_harvest()` lacked the shared financial lock order. | Fixed by locking the harvest, payment headers, reversal headers, original allocations, and allocation reversals in deterministic arrays before revalidation. |
| High | `stock_as_of()` ignored inventory direction. | Fixed by separating `in` and `out` inventory adjustments. |
| High | `record_harvest()` read state and opening stock before the stock lock. | Fixed by acquiring the advisory lock before stock-origin, farmer, and sequence validation. |
| High | Reversal completion did not lock all allocation-reversal records. | Fixed by locking every allocation-reversal row and related reversal headers for targeted allocations. |
| High | Credit sale approval violated the draft-sale CHECK constraint. | Fixed by allowing approval fields on a draft credit sale and requiring them on completed credit sales. |
| High | Future default harvest-price approval workflow was absent. | Fixed with a request table, singleton current default at Rp35,000/kg, and a function requiring distinct Bu Tuti and Pak Dedi approvals. |
| High | Payroll was caller-supplied instead of salary-history-derived. | Fixed with employee salary history effective dates and calendar-day gross calculation. |
| High | Final salary proration was incomplete. | Fixed by prorating eligible calendar days for hire/end-date overlap. |
| High | SECURITY DEFINER ownership was implicit. | Fixed with a `dsm_function_owner` NOLOGIN role and migration-end ownership transfer. |
| High | Audit reversal actions were not distinguished. | Fixed for completed payment reversals and allocation-reversal inserts. |

## Changes implemented

- Preserved the original migration and existing table relationships.
- Added a starting harvest default of Rp35,000/kg without changing existing harvest prices.
- Added `harvest_default_prices` and `harvest_default_price_requests`.
- Added `employee_salary_history`.
- Added Bu Tuti/Pak Dedi trusted profile flags and salary/change capabilities.
- Added append-only payroll correction recording; paid-payroll effect remains intentionally disabled.
- Repaired inventory posting to acquire the advisory lock before re-reading and locking the draft row.
- Repaired harvest correction to revalidate opening stock and the shared financial lock order.
- Repaired payment reversal and void-harvest lock coverage with deterministic row arrays.
- Repaired payroll effective-period derivation to split salary changes within a calendar month.
- Repaired ownership transfer membership using dynamic `current_user` and conditional object-owner filtering.
- Restricted payroll correction authorizers to Bu Tuti or Pak Dedi.
- Restricted sale handoff, unpaid harvest correction, credit approval, reversal, and salary change operations to the approved identities/capabilities.
- Preserved actual backdated timestamps and separate historical transaction records.
- Unknown historical times require an authenticated manager and are recorded with manager review metadata.
- Added/strengthened RLS and direct-write privilege restrictions.
- Added structural SQL audit assertions under `supabase/tests/foundation_audit.sql`.

## Business rules verified

- One-business MVP: no tenant ID added.
- Rp35,000/kg starting default.
- Individual harvest prices remain separate.
- Two-person harvest default approval.
- Bu Tuti-only employee salary changes.
- Monthly full payroll; no partial or advance workflow.
- Calendar-day eligibility/proration.
- Pak Dedi limited to payroll correction and harvest-default approval capabilities.
- FIFO farmer allocations and Bu Tuti-only reversal capability preserved.
- Buyer name/phone and cash/bank-transfer sale constraints preserved.
- Credit sales require Bu Tuti approval.
- Zero-price harvest/sale reason constraints preserved.
- Opening stock remains unseeded.
- Unknown historical event times cannot be silently invented.
- Archive behavior preserved.
- Asia/Jakarta business-date conversion preserved.

## Security review

- Application mutation is routed through authenticated RPC functions.
- Direct `INSERT`, `UPDATE`, and `DELETE` privileges are revoked from `authenticated`.
- RLS is enabled on all exposed application tables.
- Public and anonymous function execution is revoked.
- SECURITY DEFINER functions use fixed `search_path = ''`.
- A dedicated NOLOGIN role owns database functions.
- Pak Dedi does not receive manager status or Bu Tuti-only capabilities.
- Credit settlements and post-payment harvest adjustments remain structurally disabled until formal approval.
- No service-role credential or frontend secret was added.

## Tests performed

- Static migration inspection and line-level audit.
- Static grep checks for undeclared known variables and obsolete caller-supplied payroll gross parameters.
- `git diff --check`.
- On 2026-12-13, `npx.cmd supabase start` and `npx.cmd supabase db reset` completed successfully in the repository's full local Supabase stack.
- `foundation_audit.sql` executed successfully against the reset local Supabase PostgreSQL 17 database.
- Verified `dsm_function_owner`: NOLOGIN, NOINHERIT, non-superuser, no `BYPASSRLS`, and USAGE/CREATE on `public`/`private`.
- Verified `postgres` is a migration-role member of `dsm_function_owner` and can transfer ownership.
- No hosted Supabase project was accessed.
- Do not use a reset command to repeat these checks against the persistent local database. Clean-reset testing requires a disposable database; routine local migration application should preserve existing records.
- Expanded the audit test to check required tables/functions, owner and NOLOGIN role attributes, SECURITY DEFINER search_path/ownership, RLS/FORCE RLS, table ownership, direct authenticated DML, owner policies, Rp35,000 default, and salary effective-date uniqueness.

## Remaining unresolved blockers

- Credit installment settlement ledger and overpayment/reporting rules.
- Post-payment harvest adjustment authority and downward-adjustment/overpayment treatment.
- Effect of payroll corrections on already-paid payroll.
- Exact trust provisioning identities for Bu Tuti and Pak Dedi.
- Disposable PostgreSQL/Supabase execution and full transaction/RLS testing.
- Physical opening-stock quantity and timestamp remain go-live operational facts.

## Readiness

The migration is **ready for disposable local SQL testing** after the critical RLS/ownership repair, but it remains **not execution-verified**. It must not be declared production-ready or applied to production until PostgreSQL/Supabase execution, behavioral concurrency tests, and unresolved credit/payroll/harvest financial workflow approvals are complete.
