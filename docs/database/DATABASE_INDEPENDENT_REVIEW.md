# Independent Database Repair Review

**Scope:** `supabase/migrations/20261212000000_initial_database_foundation.sql`, `supabase/tests/foundation_audit.sql`, and `DATABASE_AUDIT_AND_FIX_REPORT.md`

**Status:** Static review plus full local Supabase start/reset and catalog-audit execution. No migration or application file was changed during review. Full Supabase Auth/RLS behavioral and concurrency testing remains untested.

> **Historical review snapshot:** The start/reset result and release assessments below describe the database revision reviewed at that time. The current application and migrations have since advanced. Treat the reset as historical evidence only; do not repeat it on a persistent database.

## Git diff status

The repaired migration, SQL test, and audit report are currently untracked (`?? supabase/` and `?? DATABASE_AUDIT_AND_FIX_REPORT.md`). Therefore, `git diff` has no baseline diff against the original migration in this working tree. The current file can be reviewed directly, but a commit-level before/after diff cannot be independently reconstructed from Git.

## Verified fixes

| Claimed fix | Independent result |
|---|---|
| Reversal undeclared variables | **Partially verified.** The variables now exist in `complete_farmer_payment_reversal()`. The function still needs execution testing. |
| `stock_as_of()` inventory direction | **Verified statically.** It now separates `direction = 'in'` and `direction = 'out'`. |
| Default Rp35,000 price | **Verified statically.** `harvest_default_prices` seeds 35000 and `record_harvest()` accepts an explicit individual price or falls back to the table default. |
| Distinct harvest-default approvals | **Implemented structurally.** Separate Bu Tuti/Pak Dedi identity flags and approval fields/functions are present. Execution and provisioning rules still require testing. |
| Salary history | **Implemented structurally.** `employee_salary_history` and `set_employee_salary()` were added. |
| Calendar-day final proration | **Implemented structurally.** Eligible inclusive calendar days are divided by actual month days. |
| Credit-sale approval constraint | **Fixed structurally.** A draft can now retain paired approval fields, and completed credit sales require them. |
| Audit reversal action | **Improved.** Allocation-reversal inserts use `REVERSE`, and completed reversal headers use `REVERSE`. |
| No sample opening stock | **Verified.** The migration does not seed stock. |

## Repairs completed after the prior review

- `dsm_function_owner` is now created or normalized to NOLOGIN/NOINHERIT/non-superuser/non-create-role/non-replication attributes.
- Public tables and views are owned by `dsm_function_owner`, with FORCE RLS and an explicit NOLOGIN owner policy.
- Broad table/sequence grants were removed; tables rely on owner model plus FORCE RLS rather than `BYPASSRLS`.
- Audit trigger and mutation function operations are expected to execute under the NOLOGIN owner policy.
- `post_inventory_adjustment()` now acquires the stock advisory lock before re-reading/locking the adjustment and checks `FOUND`.
- Harvest correction now revalidates opening origin and locks the harvest, payment, reversal, allocation, and reversal-allocation rows in documented table groups.
- Payment reversal completion now locks payment, all payment reversals, all original allocations, and all allocation reversals before validation.
- Payroll creation now splits effective salary periods within the payroll month and prorates by actual calendar days.
- Salary effective dates are unique per employee and must follow hire/end-date constraints.
- Ownership transfers now grant `dsm_function_owner` to dynamic `current_user`; only objects owned by the migration role are transferred, and the stock sequence and already-owned objects are handled safely on rerun.
- The target owner also receives USAGE/CREATE on `public` and `private`; this is the PostgreSQL ownership-transfer requirement in Supabase.

## Incorrect or incomplete fixes

### CRITICAL

1. **SECURITY DEFINER/RLS architecture requires execution verification**
   - The repaired model is structurally safer: tables/views are owned by the NOLOGIN role, FORCE RLS applies, and only the owner role has an all-operations policy.
   - It still must be parsed and executed to verify Supabase role creation/ownership and audit-trigger behavior.
   - No broad `BYPASSRLS` or application-user write policy was introduced.

### HIGH

3. **Harvest correction race fix is incomplete**
   - The function now acquires the stock advisory lock and rechecks allocations after locking the harvest.
   - It does not recheck the opening-stock origin after locking or lock the payment/allocation side of the shared financial lock order.
   - A corrected harvest effective timestamp can still be moved before the opening ledger origin because there is no origin check in the correction function.

4. **Payment reversal lock order is incomplete**
   - `complete_farmer_payment_reversal()` declares the variables and locks harvest, payment, reversal, original allocations, and targeted allocation-reversal rows.
   - It does not pre-read and lock every `farmer_payment_reversal` header that affects the targeted allocations before locking original allocations.
   - Related reversal headers are discovered only after allocation-reversal rows and original allocations are locked. This deviates from the canonical lock order and leaves a deadlock risk.

5. **`void_harvest()` lock order is only partially consistent**
   - It now attempts the documented harvest/payment/reversal/allocation/reversal-allocation order.
   - Candidate IDs are collected before locks, and some candidate queries do not account for every allocation or reversal relationship deterministically.
   - Revalidation is present, but the SQL should be execution-tested against concurrent payment/reversal operations.

6. **Payment completion has idempotency but weak retry verification**
   - A completed payment immediately returns the payment ID without verifying that allocations still exist and sum to the header amount.
   - Draft payment completion rechecks outstanding debt after harvest/payment locks.
   - Concurrent reversal/payment behavior still requires transaction-level tests.

7. **Inventory posting race**
   - `post_inventory_adjustment()` reads the adjustment before acquiring the stock advisory lock.
   - It does not re-read and lock the adjustment under the lock.
   - A stale draft row can be posted while a concurrent void changes status; the update uses `status = 'draft'` but the function does not verify `FOUND` and return success may still occur.

8. **Payroll effective-date implementation is incomplete**
   - Salary lookup uses the latest effective date at or before the payroll month end.
   - It does not handle multiple salary records on the same effective date deterministically.
   - It does not validate that a salary effective date is no earlier than the employee hire date.
   - The formula prorates the selected period, but a salary change during a month is not split by effective date.

9. **Payroll correction function is not sufficient for future paid corrections**
   - It correctly creates an append-only adjustment and does not change paid payroll.
   - The report labels the effect unresolved, so this behavior should remain an explicit blocker rather than being described as full correction support.

10. **Audit trigger classification syntax/behavior should be executed**
    - Reversal update and allocation-reversal insert classification is present.
    - The trigger's status branch is syntactically plausible but should be compiled and transaction-tested.
    - Trigger coverage exists for employee salary history and default price tables.

11. **Harvester default approval role flags are trust columns**
    - Identity flags and capabilities are client-table columns with no direct write policy or provisioning function.
    - The migration does not prove trusted provisioning; direct privileged provisioning must enforce `is_bu_tuti`, `is_pak_dedi`, and capabilities atomically.

## SQL audit test review

`foundation_audit.sql` currently tests:

- Required core tables exist.
- `dsm_function_owner` exists and is `NOLOGIN`.
- Public SECURITY DEFINER functions are owned by `dsm_function_owner`.

It does **not** test:

- SQL migration application or syntax.
- Function compilation/signatures.
- Fixed `search_path` settings.
- Private SECURITY DEFINER ownership.
- RLS enablement or policy behavior.
- Direct authenticated table DML denial.
- Role privileges, schema privileges, or function execute grants.
- FIFO allocation or reversal totals.
- Duplicate completion/idempotency.
- Concurrency, row-lock order, or deadlocks.
- Stock chronology, opening stock, negative balances, or inventory direction.
- Bu Tuti/Pak Dedi provisioning and capability isolation.
- Harvest-default dual approval.
- Salary effective-date and calendar-day payroll results.
- Trigger audit insertion or reversal action values.

The test has a potential catalog-join risk: comparing `pg_proc.oid` to a `regprocedure` loop value should be validated with PostgreSQL. It also creates no test auth users or JWT contexts.

## Critical SQL execution blockers

- Supabase/PostgreSQL role creation and ownership-transfer privileges must be verified.
- Function signatures/grants and PL/pgSQL blocks require parser/execution validation.
- Audit trigger inserts require authenticated and trigger-execution testing.
- Security-definer owner RLS behavior requires execution testing.

## High-priority blockers

- Concurrency tests for inventory posting/voiding.
- Harvest correction opening-origin and concurrent payment tests.
- Reversal and harvest lock-order/deadlock tests.
- Salary effective-period and calendar-day payroll tests.
- Payroll correction, credit settlement, and post-payment harvest adjustment unresolved business blockers.
- Removal of no `BYPASSRLS`; owner-policy validation remains required.
- Complete RLS/privilege tests for authenticated and anon roles.

## SQL execution test requirements

The migration must be executed only in a disposable local Supabase/PostgreSQL database. Required minimum tests:

1. Empty-database migration application.
2. Catalog checks for function signatures, owners, `SECURITY DEFINER`, `search_path`, and execute grants.
3. RLS and direct-DML denial tests for `authenticated` and `anon`.
4. Two distinct test identities for Bu Tuti and Pak Dedi.
5. Dual harvest-default approval and no historical harvest mutation.
6. FIFO partial payment and partial/full reversal tests.
7. Concurrent harvest correction/payment, payment/reversal, and stock operation tests.
8. Opening stock, backdated event, same-timestamp, and negative-stock tests.
9. Salary effective-date and calendar-day final proration tests.
10. Audit insert/append-only and reversal action tests.

## Final recommendation

**READY FOR LOCAL SQL TEST** at this revision.

The migration has now passed clean `supabase start` and `supabase db reset` in the full local Supabase environment, and the catalog audit passed. Behavioral RLS, Auth, concurrency, and audit tests remain required before production readiness.
