# Database Repair Changelog

## SECURITY DEFINER and RLS architecture

- Repaired `dsm_function_owner` creation/normalization to NOLOGIN, NOINHERIT, and non-administrative role attributes.
- Public application tables and views are transferred to `dsm_function_owner`.
- FORCE RLS is enabled on public application tables.
- An explicit `dsm_owner_full` policy grants the NOLOGIN owner full operations under RLS.
- No `BYPASSRLS` is granted, and application roles receive no direct write privileges.
- Audit and mutation operations execute through SECURITY DEFINER functions owned by the dedicated role, with fixed `search_path = ''`.

## Ownership-transfer root-cause repair

- `dsm_function_owner` is granted to the migration's dynamic `current_user` before ownership transfers.
- This satisfies PostgreSQL's requirement that the current migration role be able to `SET ROLE` the target owner role.
- Ownership loops transfer only objects owned by the migration role; already-owned tables, views, sequences, and functions are not re-transferred.
- The stock sequence is transferred only if it is not already owned by `dsm_function_owner`.
- The migration does not use SUPERUSER or BYPASSRLS for the owner role.
- Ownership transfer loops are restricted to DSM tables/views/functions and exclude unrelated public objects.
- Added USAGE/CREATE on `public` and `private` only for `dsm_function_owner`, as required to transfer table/view/sequence/function ownership in Supabase.
- Verified on the real local Supabase stack: `postgres` is the migration role, and ownership transfer now succeeds with NOLOGIN/NOBYPASSRLS owner attributes.
- Broad public-table, public-sequence, and function-owner privilege grants were removed.

## Inventory posting

- `post_inventory_adjustment()` now acquires `pg_advisory_xact_lock(710128001)` before reading the adjustment.
- The adjustment is re-read and locked, and status must still be `draft`.
- Posting uses `FOUND` to detect concurrent status changes.
- Chronology, opening-origin, and negative-running-balance validation remain in the transaction.

## Harvest correction

- `correct_harvest_before_allocation()` locks the stock ledger first, locks the harvest, and revalidates payment allocations.
- It revalidates the opening-stock origin and rejects corrected timestamps before that origin.
- It follows harvest, parent payment, reversal header, original allocation, and allocation-reversal lock groups.
- Paid or partially paid harvest records cannot be silently overwritten.

## Payment and reversal locking

- `complete_farmer_payment_reversal()` now declares all variables and uses deterministic row arrays.
- It locks harvests, parent payment, all payment reversals, all original allocations for the payment, and all allocation reversals.
- It re-reads reversal/payment status after locks and revalidates cumulative reversal totals.
- Completion remains idempotent and changed retry payloads remain conflicts.
- `void_harvest()` retains deterministic financial row locking and stock-lock behavior.
- `complete_farmer_payment()` verifies a completed payment's allocation sum.

## Payroll

- Added `employee_salary_history` with one salary row per employee/effective date.
- `set_employee_salary()` restricts changes to Bu Tuti and validates effective dates against employee hire/end dates.
- `create_draft_payroll()` derives gross payroll from effective salary history.
- Payroll is split into calendar-day salary periods when salary changes during the month.
- Final payroll uses the employee's eligible hire/end-date period and actual month calendar days.
- One full monthly settlement remains the only workflow.
- Paid-payroll corrections remain append-only and do not silently change paid payroll.

## Explicit unresolved workflows

- Credit installment settlements remain not implemented.
- Post-payment harvest adjustments remain blocked.
- Paid-payroll correction effects remain blocked pending formal approval.
- Opening-stock quantity/timestamp remain go-live facts.
- Bu Tuti/Pak Dedi identity provisioning remains a trusted setup task.
