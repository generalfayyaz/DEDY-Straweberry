# Dedy Strobery Manager — Database Technical Specification

**Status:** Canonical pre-implementation design baseline. It supersedes conflicting technical details in `SUPABASE_DATABASE_PLAN.md`; it is not the as-built schema. SQL migrations now exist under `../../supabase/migrations/`. This document preserves business rules and design intent; verify implemented behavior against the migrations.

## Decision classification

- **Confirmed project decision:** Approved business rule.
- **Awaiting formal business approval:** A recognized topic whose exact implementation rule is not yet approved.
- **Unresolved business decision:** No approved rule; do not infer or implement.
- **Operational detail at go-live:** A measured fact or local assignment collected at go-live.
- **Technical design item:** A database implementation choice governed by a confirmed business rule and requiring Stage A review.

## 1. Scope and approved business direction

The project is a vanilla HTML/CSS/JavaScript prototype styled around a warm cream/white surface, strawberry-red and leaf-green accents, high-legibility Inter typography, and simple responsive workflows. This specification does not require redesigning those screens.

The current Login, Dashboard, Data Petani, and Input Panen screens are prototypes. They use sample data and `localStorage`; authentication is not real, and the Sales, Employees, and Payroll workflows do not yet have screens.

### Confirmed

- Bu Tuti and Pak Dedi have separate application accounts. Bu Tuti is the initial application user with the manager role. Pak Dedi has limited named permissions and no general-manager access.
- Additional staff accounts are planned; their exact roles and permissions remain to be formally approved.
- Account creation is invitation/trusted creation only; public sign-up is disabled.
- Actual farmer payments must be recorded, including partial payments.
- Physically count opening stock at go-live; the prototype's 45 kg is not real stock. Use the opening count only for the operational ledger and keep historical transactions separately.
- Historical transactions are permitted with backdated event dates and times. Unknown actual times require manager review; never invent or silently substitute a timestamp.
- Harvest prices are stored per harvest; individual harvest prices may differ. Rp35,000/kg is the selected starting default. Future default-price changes require both Bu Tuti and Pak Dedi and do not alter historical harvest prices.
- Bu Tuti alone may correct unpaid harvest weight/price records before payment allocation. Paid harvest corrections use separate financial adjustments.
- Farmer payment methods are cash, bank transfer, and e-wallet. Payment allocation is automatic FIFO. Bu Tuti alone approves farmer-payment reversals; the allowed types are `funds_returned` and `record_correction`.
- Initial sales are strawberries measured in kilograms.
- Every sale requires buyer name and phone. Sale payment methods are cash and bank transfer. Credit sales require Bu Tuti's approval and support installment payments. Credit settlements accept cash and bank transfer only.
- Payroll is monthly, based on fixed monthly salary, with one full payment per month; partial salary payments and advances are not part of the approved workflow. Final salary is automatically prorated using calendar days when an employee leaves.
- Payroll corrections are separate positive or negative adjustments. Bu Tuti or Pak Dedi may individually authorize a correction. Salary changes are controlled by Bu Tuti. No separate salary-deduction feature is in the first release.
- Correction records preserve the payroll reference, original amount, corrected amount or signed adjustment, mandatory reason, authorizing user, timestamp, and audit history.
- Zero-price harvests and sales are allowed with a mandatory reason.
- Weight precision is 0.01 kg. Duplicate farmer phone numbers are allowed with a warning.
- Farmers and employees are archived, not hard-deleted; transaction history is retained.
- The MVP is single-business and may be expanded later.
- Backdated stock events are allowed with the actual event timestamp, separate from record-creation time.
- Business reporting uses Asia/Jakarta (WIB).
- Bu Tuti confirms the actual handoff date and time when strawberries physically leave usable stock.

### Provisional technical choices

- Per-user database capabilities will enforce the named approvals and handoff actions; roles do not automatically grant them.
- A deterministic FIFO tie-break for harvests with the same harvest date is an implementation detail; use the documented `harvest_date`, `stock_effective_at`, UUID order and validate it in Stage A.

### Pending business and operational rules

- **Awaiting formal approval:** Additional staff roles and exact permissions.
- **Awaiting formal approval:** Post-payment harvest adjustment authority and treatment of adjusted payable below amounts already paid.
- **Awaiting formal approval:** Credit installment timing, allocation, settlement-ledger structure, and reporting.
- **Awaiting formal approval:** Salary source/effective dates and the effect of payroll corrections on already-paid payroll.
- **Operational detail at go-live:** Actual opening-stock quantity and count timestamp.
- **Operational detail at go-live:** The assigned manager-review route for events with unknown actual times.
- **Out of first-release scope:** Attendance-based pay and a separate salary-deduction feature are not approved.

## 2. Final proposed tables and relationships

### Shared data conventions

- Use UUID primary keys for application tables; use `date` for business dates and `timestamptz` for actual event/audit instants.
- Use `numeric(10,2)` for kg, and whole-Rupiah `bigint` values for prices and amounts. Store phone numbers as `text`.
- Use `NOT NULL`, `CHECK`, foreign keys, and unique constraints as listed below. Maintain `updated_at` in the database.
- UUID primary keys and `created_at` timestamps receive database defaults. `updated_at` is maintained by a database trigger. Idempotency keys are caller-generated UUIDs, not financial totals.
- PostgREST may return PostgreSQL `bigint` values as decimal strings. The browser must not convert financial totals through an imprecise JavaScript `Number`; use the decimal string/`BigInt` for display and leave authoritative arithmetic to PostgreSQL.
- Do not accept client-calculated financial totals as authoritative. Keep calculated totals in database views/functions.
- The confirmed MVP is single-business and may be expanded later. Do not add tenant IDs now; future multi-business support requires a reviewed schema/RLS migration.

### `user_profiles`

Maps a Supabase Auth identity to an application profile. Passwords and credentials remain exclusively in Supabase Auth.

| Column | Type | Constraints |
|---|---|---|
| `user_id` | `uuid` | PK; FK to `auth.users.id` |
| `display_name` | `text` | NOT NULL |
| `role` | `text` | NOT NULL; initial user role is confirmed as `manager`; staff role vocabulary remains to be designed |
| `is_active` | `boolean` | NOT NULL, default `true` |
| `can_confirm_sale_handoff` | `boolean` | NOT NULL, default `false`; trusted per-user capability |
| `can_authorize_payroll_correction` | `boolean` | NOT NULL, default `false`; trusted per-user capability |
| `can_authorize_farmer_payment_reversal` | `boolean` | NOT NULL, default `false`; trusted per-user capability for Bu Tuti |
| `can_approve_credit_sale` | `boolean` | NOT NULL, default `false`; trusted per-user capability for Bu Tuti |
| `can_approve_harvest_price_default_change` | `boolean` | NOT NULL, default `false`; trusted per-user capability for Bu Tuti and Pak Dedi |
| `created_at` | `timestamptz` | NOT NULL, default database time |

No client insert/update/delete is allowed on profiles. A trusted provisioning process creates separate Auth users and profiles for Bu Tuti and Pak Dedi, assigns Bu Tuti's confirmed `manager` role, and explicitly grants each user's only the approved per-user capabilities. Pak Dedi receives limited named permissions and no general-manager role/capabilities. Staff role/permission assignments remain to be formally approved; a role does not automatically grant named capabilities.

### `farmers`

| Column | Type | Constraints |
|---|---|---|
| `id` | `uuid` | PK |
| `name` | `text` | NOT NULL |
| `phone` | `text` | NOT NULL; duplicates allowed; application warns but does not block |
| `address` | `text` | NOT NULL |
| `is_active` | `boolean` | NOT NULL, default `true`; `false` archives |
| `created_at`, `updated_at` | `timestamptz` | NOT NULL |

### `harvests`

| Column | Type | Constraints |
|---|---|---|
| `id` | `uuid` | PK |
| `farmer_id` | `uuid` | NOT NULL; FK to `farmers.id ON DELETE RESTRICT` |
| `harvest_date` | `date` | NOT NULL business date |
| `weight_kg` | `numeric(10,2)` | NOT NULL, `> 0` |
| `price_per_kg_idr` | `bigint` | NOT NULL, `>= 0`; the selected starting default is Rp35,000/kg and may be overridden per harvest; zero requires a nonblank `zero_price_reason` |
| `zero_price_reason` | `text` | Required and nonblank when `price_per_kg_idr = 0`; otherwise optional |
| `status` | `text` | NOT NULL; allowed: `recorded`, `voided` |
| `stock_effective_at` | `timestamptz` | Required when recorded; the instant the fruit became available |
| `stock_event_order` | `bigint` | Required when recorded; UNIQUE; assigned from one shared database sequence while holding the stock lock |
| `notes` | `text` | Optional |
| `created_at`, `updated_at` | `timestamptz` | NOT NULL |

The unit price is captured on each harvest and is not changed by later default-price changes. Rp35,000/kg is the selected starting default. An individual harvest may preserve an explicit different price. Changing an approved default requires separate authenticated approval by Bu Tuti and Pak Dedi and applies only to future harvest entries. Store the request and both distinct approvals; apply the new default only after both approve. Never trust caller-supplied approver IDs or display names. Database calculation: `round(weight_kg * price_per_kg_idr)` IDR. Bu Tuti alone may correct an unpaid harvest; a paid harvest correction is a separate financial adjustment. Voiding a harvest is a controlled operation described in section 5.

Before any payment allocation exists, an authorized correction function may update harvest weight/price and must audit before/after values. After a partial payment, do not rewrite the harvest price/weight; create a separate financial adjustment as described below.

### `harvest_financial_adjustments`

Proposed append-only adjustment ledger for correcting a harvest's payable after payment allocation; separate from actual farmer payments and their reversals.

| Column | Type | Constraints |
|---|---|---|
| `id` | `uuid` | PK |
| `harvest_id` | `uuid` | NOT NULL; FK to `harvests.id ON DELETE RESTRICT` |
| `amount_delta_idr` | `bigint` | NOT NULL, nonzero; positive increases payable, negative decreases payable |
| `reason` | `text` | NOT NULL, nonblank |
| `recorded_by_user_id` | `uuid` | NOT NULL; FK to `user_profiles.user_id`, must equal verified `auth.uid()` |
| `created_at` | `timestamptz` | NOT NULL, database-generated |

Audit every adjustment. `adjusted_payable_idr = base harvest payable + sum(adjustment deltas)`; outstanding is adjusted payable less net farmer payments. The authorization for making these adjustments and the treatment when a downward adjustment would make adjusted payable less than amounts already paid await formal business approval. Do not allow an adjustment function until those rules are approved.

### `farmer_payments`

Represents money actually paid to a farmer, not the amount merely owed for harvested fruit.

| Column | Type | Constraints |
|---|---|---|
| `id` | `uuid` | PK |
| `farmer_id` | `uuid` | NOT NULL; FK to `farmers.id ON DELETE RESTRICT` |
| `payment_date` | `date` | NOT NULL business date paid |
| `amount_idr` | `bigint` | NOT NULL, `> 0` |
| `payment_method` | `text` | NOT NULL; allowed values: `cash`, `bank_transfer`, `e_wallet` |
| `status` | `text` | NOT NULL; allowed: `draft`, `completed`, `voided` |
| `idempotency_key` | `uuid` | NOT NULL, UNIQUE; identifies the trusted create request |
| `notes` | `text` | Optional |
| `created_at`, `updated_at` | `timestamptz` | NOT NULL |

### `farmer_payment_allocations`

Connects a payment to one or more harvests. Each allocation is a positive whole-Rupiah amount.

| Column | Type | Constraints |
|---|---|---|
| `id` | `uuid` | PK |
| `payment_id` | `uuid` | NOT NULL; FK to `farmer_payments.id ON DELETE RESTRICT` |
| `harvest_id` | `uuid` | NOT NULL; FK to `harvests.id ON DELETE RESTRICT` |
| `amount_idr` | `bigint` | NOT NULL, `> 0` |
| `created_at` | `timestamptz` | NOT NULL |

Add `UNIQUE (payment_id, harvest_id)`. The UUID `id` makes every allocation addressable by the audit log's UUID `record_id`; the unique pair still prevents duplicate allocation rows for the same payment/harvest.

### `farmer_payment_reversals`

Records a completed return of funds or a controlled correction of a completed payment record. It does not change or delete the original completed payment.

| Column | Type | Constraints |
|---|---|---|
| `id` | `uuid` | PK |
| `payment_id` | `uuid` | NOT NULL; FK to `farmer_payments.id ON DELETE RESTRICT` |
| `reversal_date` | `date` | NOT NULL business date |
| `amount_idr` | `bigint` | NOT NULL, `> 0` |
| `reversal_kind` | `text` | NOT NULL; `funds_returned` or `record_correction` |
| `payment_method` | `text` | Required for `funds_returned`; NULL for `record_correction`; permitted values are `cash`, `bank_transfer`, `e_wallet` |
| `reason` | `text` | NOT NULL |
| `status` | `text` | NOT NULL; `draft`, `completed`, or `voided` |
| `idempotency_key` | `uuid` | NOT NULL, UNIQUE |
| `created_at`, `updated_at` | `timestamptz` | NOT NULL |

### `farmer_payment_allocation_reversals`

Connects a reversal to the original completed allocation(s). A reversal can cover multiple allocations; one allocation can be reversed in multiple partial reversals.

| Column | Type | Constraints |
|---|---|---|
| `id` | `uuid` | PK |
| `reversal_id` | `uuid` | NOT NULL; FK to `farmer_payment_reversals.id ON DELETE RESTRICT` |
| `allocation_id` | `uuid` | NOT NULL; FK to `farmer_payment_allocations.id ON DELETE RESTRICT` |
| `amount_idr` | `bigint` | NOT NULL, `> 0` |
| `created_at` | `timestamptz` | NOT NULL |

Add `UNIQUE (reversal_id, allocation_id)`. The controlled completion function verifies that every allocation belongs to the reversal's payment and that cumulative completed reversals do not exceed the original allocation.

### `sales`

One row represents a sale of strawberries by kilogram; no product catalog or multi-product support is proposed.

| Column | Type | Constraints |
|---|---|---|
| `id` | `uuid` | PK |
| `sale_date` | `date` | NOT NULL business date |
| `quantity_kg` | `numeric(10,2)` | NOT NULL, `> 0` |
| `price_per_kg_idr` | `bigint` | NOT NULL, `>= 0`; zero requires a nonblank `zero_price_reason` |
| `zero_price_reason` | `text` | Required and nonblank when `price_per_kg_idr = 0`; otherwise optional |
| `buyer_name` | `text` | NOT NULL |
| `buyer_phone` | `text` | NOT NULL |
| `payment_method` | `text` | `cash` or `bank_transfer` for positive-price non-credit sales; NULL for approved credit sales and permitted for zero-price non-credit sales |
| `is_credit_sale` | `boolean` | NOT NULL, default `false` |
| `credit_approved_by_user_id` | `uuid` | Required for credit sales; FK to `user_profiles.user_id`, must be verified Bu Tuti |
| `credit_approved_at` | `timestamptz` | Required for credit sales; database-generated |
| `status` | `text` | NOT NULL; allowed: `draft`, `completed`, `voided` |
| `stock_effective_at` | `timestamptz` | Required when completed; the instant fruit leaves usable stock |
| `stock_event_order` | `bigint` | Required when completed; UNIQUE; assigned from the shared sequence under the stock lock |
| `notes` | `text` | Optional |
| `created_at`, `updated_at` | `timestamptz` | NOT NULL |

Database calculation: `round(quantity_kg * price_per_kg_idr)`. Draft sales do not affect stock; completed sales reduce it; voided sales remain in history and do not reduce it.

For credit sales, `payment_method` is NULL and the record must include Bu Tuti's explicit approval identity/timestamp. Credit sales support installment settlements, and each accepted settlement uses cash or bank transfer. For a non-credit sale with a positive price, `payment_method` is `cash` or `bank_transfer` and credit approval fields are NULL. A zero-price non-credit sale may have no payment method; do not infer a settlement classification. Enforce these relationships with a row `CHECK`, including nonblank buyer name and phone and a nonblank reason whenever price is zero. Credit approval requires Bu Tuti's explicit `can_approve_credit_sale` capability. Exact credit installment timing and settlement recording/reporting remain awaiting formal approval; no schedule or ledger behavior is assumed until approved.

`stock_effective_at` is NULL while a sale is draft. **Confirmed operational rule:** Bu Tuti confirms the actual handoff date and time when strawberries physically leave usable stock. The completion request supplies that actual timestamp; it is separate from draft creation and record creation timestamps. If the handoff occurred earlier, enter its actual local date/time. Never use draft creation time or a planned/future handoff time as the stock-effective instant. The corresponding `sale_date` must match the confirmed instant's WIB calendar date. The database operation must require an authenticated active profile with the explicit `can_confirm_sale_handoff` capability. Bu Tuti is authorized; future staff or manager accounts receive no capability automatically.

### `inventory_adjustments`

Represents stock movements not already recorded as a harvest or sale.

| Column | Type | Constraints |
|---|---|---|
| `id` | `uuid` | PK |
| `movement_date` | `date` | NOT NULL business date |
| `direction` | `text` | NOT NULL; allowed: `in`, `out` |
| `reason` | `text` | NOT NULL; allowed: `opening_balance`, `spoilage`, `damage`, `return`, `correction` |
| `quantity_kg` | `numeric(10,2)` | NOT NULL, `> 0` |
| `status` | `text` | NOT NULL; allowed: `draft`, `posted`, `voided` |
| `stock_effective_at` | `timestamptz` | Required when posted; the instant stock changes |
| `stock_event_order` | `bigint` | Required when posted; UNIQUE; assigned from the shared sequence under the stock lock |
| `notes` | `text` | Optional; required for a correction |
| `created_at`, `updated_at` | `timestamptz` | NOT NULL |

Direction/reason checks: `opening_balance` is `in`; `spoilage` and `damage` are `out`; `return` is `in` only when fruit is physically returned to usable stock; `correction` may be either direction and requires notes. Do not record harvests or sales a second time as adjustments. Enforce at most one non-voided opening-balance event for this single-business model.

### `employees`

| Column | Type | Constraints |
|---|---|---|
| `id` | `uuid` | PK |
| `full_name` | `text` | NOT NULL |
| `phone` | `text` | Optional |
| `position` | `text` | Optional |
| `hire_date` | `date` | Optional |
| `employment_end_date` | `date` | Optional while active; required by the archive function and last eligible employment date |
| `is_active` | `boolean` | NOT NULL, default `true`; `false` archives |
| `created_at`, `updated_at` | `timestamptz` | NOT NULL |

An employee is not an application login unless separately approved.

### `payroll`

Exactly one active payroll record per employee and calendar month.

| Column | Type | Constraints |
|---|---|---|
| `id` | `uuid` | PK |
| `employee_id` | `uuid` | NOT NULL; FK to `employees.id ON DELETE RESTRICT` |
| `payroll_month` | `date` | NOT NULL; must be the first calendar day of the month |
| `gross_amount_idr` | `bigint` | NOT NULL, `>= 0` |
| `deductions_idr` | `bigint` | NOT NULL, default zero, `>= 0` and `<= gross_amount_idr`; no separate deduction workflow or deduction edit feature in release 1 |
| `status` | `text` | NOT NULL; allowed: `draft`, `due`, `paid`, `voided` |
| `paid_at` | `timestamptz` | Required exactly when status is `paid`; otherwise NULL |
| `notes` | `text` | Optional |
| `created_at`, `updated_at` | `timestamptz` | NOT NULL |

Enforce one non-voided row with a partial unique index on (`employee_id`, `payroll_month`) where status is not `voided`. Voided records remain available for history and may be replaced. Net is calculated as gross minus deductions; this release has no separate salary-deduction feature, so deductions remain zero unless future formal approval adds a controlled rule. A payroll month is eligible if its calendar period overlaps the employee's known inclusive hire/end dates. Final salary is automatically prorated using calendar days when an employee leaves. Archiving does not block settlement of an eligible past or final month.

The approved payroll workflow uses a fixed monthly salary and one full payment per month. `paid` means the full net amount is paid in one payment; partial salary payments and advances are not allowed in this workflow.

### `payroll_corrections`

Proposed append-only correction record; it is not a farmer-payment reversal and must not reuse farmer-payment reversal tables or logic.

| Column | Type | Constraints |
|---|---|---|
| `id` | `uuid` | PK |
| `payroll_id` | `uuid` | NOT NULL; FK to `payroll.id ON DELETE RESTRICT` |
| `original_amount_idr` | `bigint` | NOT NULL, `>= 0` |
| `corrected_amount_idr` | `bigint` | NOT NULL, `>= 0` |
| `correction_reason` | `text` | NOT NULL, nonblank |
| `authorized_by_user_id` | `uuid` | NOT NULL; FK to `user_profiles.user_id`, must equal verified `auth.uid()` |
| `corrected_at` | `timestamptz` | NOT NULL, database-generated |
| `created_at` | `timestamptz` | NOT NULL, database-generated |

Every correction is audited and retained as a positive or negative adjustment to the payroll outcome. Bu Tuti or Pak Dedi may individually authorize it; no second approval is required. The correction function must verify the caller's explicit `can_authorize_payroll_correction` capability. Salary changes themselves are controlled by Bu Tuti. The effect of a correction on an already-paid payroll record and the salary-source/effective-date mechanism await formal approval; do not implement a correction effect until that is settled.

### `audit_logs`

Defined in section 7. All record identifiers, including allocation identifiers, are UUIDs so `record_id uuid` can represent any affected row.

### Relationships

- `auth.users` **1:1** `user_profiles`.
- `farmers` **1:many** `harvests`.
- `harvests` **1:many** `harvest_financial_adjustments`; adjustments change payable only and are not cash payments.
- `farmers` **1:many** `farmer_payments`.
- `farmer_payments` **1:many** `farmer_payment_allocations`; `harvests` **1:many** allocations. This supports one payment over several harvests and several partial payments against one harvest.
- `farmer_payments` **1:many** `farmer_payment_reversals`; reversals **1:many** allocation reversals; original allocations **1:many** allocation reversals.
- `employees` **1:many** `payroll`.
- `payroll` **1:many** `payroll_corrections`.
- `sales` and `inventory_adjustments` are stock ledger sources. A single physical movement must appear only once.

### Proposed indexes

- `harvests(farmer_id, harvest_date)`, `harvests(status, harvest_date)`, `harvest_financial_adjustments(harvest_id, created_at)`.
- `farmer_payments(farmer_id, payment_date)`, `farmer_payment_allocations(harvest_id)`, `farmer_payment_reversals(payment_id, reversal_date)`, `farmer_payment_allocation_reversals(allocation_id)`.
- `sales(status, sale_date)`, `inventory_adjustments(status, movement_date)`.
- `payroll(employee_id, payroll_month)`.
- `payroll_corrections(payroll_id, corrected_at)`.
- Primary keys, foreign keys with relevant lookup needs, and unique constraints should be indexed appropriately; avoid redundant indexes.

### Constraint and enforcement contract

| Rule | Enforcement |
|---|---|
| Listed primary keys, foreign keys, unique keys, allocation IDs and idempotency keys | PK/FK/UNIQUE constraints; historical FKs use `ON DELETE RESTRICT` |
| Allowed statuses and payment methods | Row `CHECK` constraints using the table's explicitly listed values; farmer payment methods are cash/bank transfer/e-wallet and sale methods are cash/bank transfer |
| Application profile role and capabilities | Trusted provisioning only; Bu Tuti's initial role is confirmed as `manager`; separate Pak Dedi and additional staff role/permission mappings require formal approval. Users cannot change role, active status, or per-user capabilities; named capabilities do not follow automatically from a role |
| Positive kg, payment, allocation and reversal amounts | Row `CHECK` constraints (`> 0`); payroll gross is `>= 0`; deductions are `>= 0 AND <= gross` |
| Harvest/sale unit price and reason | Row `CHECK`: price is nonnegative; when price is zero, `zero_price_reason` is nonblank. Positive prices need no zero-price reason |
| Sale buyer and settlement fields | Row `CHECK` requires nonblank buyer name/phone and consistent credit/payment-method/approval fields; positive-price non-credit sales use cash/bank transfer, credit requires Bu Tuti approval, and the exact zero-price settlement classification awaits formal approval |
| Payroll month and `paid_at` | Row checks: month is first day; `paid_at IS NOT NULL` iff status is `paid` |
| Reversal kind/method relationship | Row `CHECK`: `funds_returned` requires an allowed method; `record_correction` requires NULL method |
| Employee archive/date integrity | Row `CHECK`: if both dates exist, `employment_end_date >= hire_date`; `is_active = false` requires non-NULL `employment_end_date` |
| Payroll month overlaps known employment dates | Controlled payroll function validates the monthly period against hire/end dates; final salary is prorated using calendar days |
| Payroll correction amounts and required reason | Row checks require non-negative amounts and nonblank reason; controlled correction function validates authorization and payroll reference |
| Payroll correction authorizer | Controlled function requires active profile and explicit `can_authorize_payroll_correction`; the verified caller is the recorded authorizer |
| Inventory direction/reason and correction notes | Row `CHECK`: opening balance=in; spoilage/damage=out; return=in; correction=either direction with nonblank notes |
| One non-voided opening balance; one non-voided payroll per employee/month | Partial unique indexes |
| Audit actor type and paired actor fields | Row `CHECK`; use the exact conditions in section 7 |
| Audit action/table allow-list and `record_id` correspondence | Controlled trigger/function validation; polymorphic `record_id` intentionally has no ordinary FK |
| Payment/allocation farmer ownership, exact totals, FIFO allocation, and cumulative allocation/reversal limits | Controlled functions with row locks and one transaction; ordinary row checks cannot enforce cross-row sums. FIFO order is harvest date, actual stock-effective time, then UUID |
| Valid status transitions, business-date/effective-time correspondence, stock sequence assignment and chronological non-negative balances | Controlled functions and, where needed, a trigger rejecting direct/invalid state changes |
| `updated_at` and event timestamps | Database defaults/triggers; clients do not supply authoritative timestamps |

Status checks validate vocabulary, not authorization or transitions. UUID primary keys and `created_at` have database defaults; `updated_at` is maintained by a trigger. `stock_event_order` uses the one shared database sequence described in section 4.

## 3. Payment allocation rules

For each recorded harvest:

`payable_idr = round(weight_kg * price_per_kg_idr)`

`gross_paid_idr = sum(completed original allocation amounts)`

`reversed_idr = sum(completed allocation-reversal amounts)`

`net_paid_idr = gross_paid_idr - reversed_idr`

`adjusted_payable_idr = payable_idr + sum(harvest_financial_adjustments.amount_delta_idr)`

`outstanding_idr = adjusted_payable_idr - net_paid_idr`

Rules:

1. Draft payments/reversals do not affect balances. Voided payments/reversals remain in history but are excluded. A completed payment remains completed; a reversal is a separate record.
2. Payment completion automatically allocates the full amount by FIFO across that farmer's recorded harvests with outstanding balances. Order harvests by `harvest_date`, then `stock_effective_at`, then UUID ascending for deterministic same-date ordering. The sum of generated allocations must exactly equal `farmer_payments.amount_idr`; reject a payment greater than total outstanding debt.
3. A completed reversal must have allocation reversals to original allocations under that payment, summing exactly to the reversal amount.
4. Cumulative completed reversals against an original allocation cannot exceed it; net paid against a harvest must remain between zero and adjusted payable. Until adjustment authorization and overpayment treatment are approved, no post-payment adjustment function is enabled.
5. Allocation amounts are positive. `UNIQUE (payment_id, harvest_id)` prevents duplicate allocation rows per payment. Never sum payment headers and their allocations as separate payments.
6. Only completed reversal allocation amounts reduce net paid. `funds_returned` records actual returned money; `record_correction` records an erroneous payment entry and does not claim cash was returned. Reports distinguish these kinds. Only Bu Tuti may complete a payment reversal.
7. Completed payment and reversal records are immutable. A harvest may be voided only when net paid is zero and all original completed allocations have been resolved by completed reversals; the original history remains.
8. Archived farmers may receive payments for recorded harvests with outstanding balances. Archive blocks new harvests, not settlement of existing debt.

Aggregate limits cannot be guaranteed by ordinary row `CHECK` constraints. Controlled functions lock all affected rows using the common table order defined below. Any failed validation raises an error and rolls back the full RPC transaction.

### Idempotent payment and reversal creation

The idempotency key identifies a create request; compare the following canonical typed request fields, excluding the key itself, authenticated actor context, generated IDs, and timestamps:

- Payment creation: `farmer_id`, `payment_date`, `amount_idr`, `payment_method`, and `notes`.
- Reversal creation: `payment_id`, `reversal_date`, `amount_idr`, `reversal_kind`, `payment_method`, and `reason`.

Before comparison, trim text values and normalize empty optional text to NULL; reject blank required text such as reversal `reason`. Enum values, UUIDs, dates, and integer amounts use their canonical database values. Same key plus the same canonical fields returns the existing row in its current state, including after completion. Same key with any different canonical field is a conflict and must not mutate data. Payment completion computes FIFO allocations inside the database and accepts no allocation payload; a retry returns the saved allocation result without creating new rows. Reversal completion retries must use the same allocation-reversal set (unique target IDs and exact amounts); changed sets conflict. Never create a second transaction to recover a lost response.

### Shared financial row-lock order

Before changing payment allocations, reversal allocations, or voiding a harvest, first read candidate IDs without row locks, then acquire row locks in this common order, sorting IDs ascending within each table:

1. All affected `harvests`.
2. All affected parent `farmer_payments`.
3. All affected `farmer_payment_reversals`.
4. All affected original `farmer_payment_allocations`.
5. All affected `farmer_payment_allocation_reversals`.

After acquiring locks, re-read and validate every relationship, status, amount, and aggregate. Payment completion, reversal completion, and harvest voiding must all follow this order. `void_harvest` also takes the stock advisory lock before any row lock; that advisory lock is a separate resource and is never acquired by payment/reversal completion. Header-only draft voids must not wait on lower-order rows. On deadlock or serialization failure, roll back and retry the entire RPC; never retry only part of the operation.

## 4. Stock consistency and concurrency strategy

### Chronological stock ledger and as-of balance

Each recorded harvest, completed sale, or posted adjustment has a `stock_effective_at` instant and `stock_event_order`. The effective instant represents when fruit physically became available, left stock, or was adjusted—not when a backdated record was entered. Its local date must match the corresponding business-date column in `Asia/Jakarta`.

For contemporaneous harvest/adjustment entry, database time may be used only when recording coincides with the physical stock event. A backdated entry requires an explicit effective local date and time; do not infer a time from a date-only value. Sale completion follows the stricter operator-confirmed timestamp rule below. Reject future-effective events. If the actual time cannot be established, resolve that business case before posting.

The physically confirmed opening-balance adjustment is the beginning of the operational stock ledger. Its effective instant is the ledger origin. Operational harvests, sales, and adjustments earlier than that origin are not accepted into this ledger; they remain separate historical records and cannot alter the opening count or operational balances. The physical opening quantity is the actual stock count at go-live, not an estimate derived from historical transactions. `stock_as_of(D)` for a date whose closing boundary is before the ledger origin is unavailable/unknown, not zero.

Assign `stock_event_order` from one shared database sequence while holding the stock advisory lock. Process events in `(stock_effective_at, stock_event_order)` order. For identical timestamps, the lower sequence is a deterministic **administrative tie-breaker only**; it does not prove or claim the physical order of events. Because the lock is held through commit, sequence assignment is serialized. Sequence gaps after rollback are harmless. The sequence is generated by the database and never client-supplied or edited.

Each source table has a unique constraint on `stock_event_order`; global uniqueness across source tables comes from the same sequence and is preserved by denying direct application writes. Do not assign operational stock events an effective instant earlier than the opening-ledger origin.

For business date `D` on/after ledger initialization, `stock_as_of(D)` is the closing balance through the exclusive boundary at midnight after `D` in `Asia/Jakarta`. Exclude voided events. An opening balance contributes only after physical confirmation and posting; the prototype's 45 kg is never seeded. Record a physical customer return as an `in` adjustment, not by removing a completed sale.

Backdated events are allowed when their actual event time is known and every chronological running balance from the insertion point onward—including later events on the same business date—remains non-negative. Otherwise reject and require source-record correction or a valid later effective time. This prevents a later same-day harvest from justifying an earlier sale. If the actual time is unknown, the event requires manager review and must not be posted with an invented or silently substituted timestamp.

### Preventing concurrent overselling

All stock-changing functions acquire the same transaction-scoped PostgreSQL advisory lock (`pg_advisory_xact_lock`) for this single ledger **before** reading stock or locking target rows. Its key is a fixed internal constant, never caller-supplied. Use `READ COMMITTED` for the RPC transaction so statements after a lock wait see a fresh committed ledger snapshot; if the host uses a stricter isolation level, serialization failures must abort and be retried as a whole. Under the lock, assign the sequence, read the ledger, validate the chronological candidate, write the event/state and audit record, then commit while retaining the lock.

The lock is mandatory for harvest recording/voiding, sale completion/voiding, and adjustment posting/voiding. Check a sale against the running balance immediately before its assigned chronological position. For backdated events or voids, recalculate every later running balance and reject any negative prefix—not merely a negative day-end total. Direct application DML on stock-affecting fields is denied. Serialization/deadlock errors roll back and return a retryable error.

Harvest recording, sale completion/voiding, adjustment posting/voiding, and harvest voiding are single transactions. Failure at validation, balance check, audit insertion, or write rolls back the operation. Add location-scoped keys/balances before supporting multiple stock locations.

## 5. Required controlled database functions

These are behavioral specifications, not SQL implementations. Every mutating function must:

- Require `auth.uid()` for application calls and verify an active `user_profiles` row.
- For ordinary operations, require the active user's explicit permission under the Stage A role/permission matrix; Bu Tuti's confirmed initial role is `manager`. Do not assume future staff inherit permissions from a role. For operations assigned to named per-user capabilities below, require the specific trusted capability instead of relying on a generic role.
- Accept no caller-supplied actor ID or role.
- Validate the current status and all table constraints before mutation.
- Write the business change and audit record in the same transaction.
- Raise a clear exception on failure; PostgreSQL/PostgREST must roll back every write in that RPC.
- Be callable only by `authenticated` as specifically granted. Revoke execute from `PUBLIC` and `anon`.

| Function | Required behavior |
|---|---|
| `create_farmer(...)`, `update_farmer(...)`, `archive_farmer(farmer_id)` | Active-manager-only CRUD without hard delete. Validate required fields; archive is terminal for new harvest activity but does not block payment settlement for existing debt. |
| `record_harvest(...)` | Validate an active farmer, positive kg, nonnegative price, and a nonblank reason when price is zero. Use Rp35,000/kg as the selected starting default only when an omitted price is governed by the approved default; preserve any explicit individual price. Require/derive `stock_effective_at` as defined in section 4. Take the stock lock, assign sequence, insert `recorded`, validate the resulting timeline, and audit atomically. No client total is accepted. |
| `correct_harvest_before_allocation(harvest_id, ...)` | Correct an unpaid recorded weight/price only while no payment allocation exists. Restrict invocation to Bu Tuti. Validate price and zero-price reason, lock the harvest and stock ledger in the common order, recompute its stock effect and payable, validate all later stock balances, and audit before/after values atomically. |
| `request_harvest_default_price_change(...)`, `approve_harvest_default_price_change(request_id)` | Track a requested future default price and two distinct approvals. The authenticated identities must be verified against the trusted Bu Tuti and Pak Dedi account mapping; caller-supplied approver IDs/names are rejected. Apply the new default only after both approve, audit each approval and the change, and never update historical harvest prices. The exact request/configuration storage is a Stage A technical design item. |
| `void_harvest(harvest_id, reason)` | Take stock advisory lock, then follow the shared financial row-lock order in section 3: harvest first, then affected payment/reversal headers and allocations. Require `recorded`, net paid zero, and all completed original allocations fully reversed. Validate timeline after removal; mark terminal `voided` and audit. |
| `create_draft_farmer_payment(..., idempotency_key)` | Validate a farmer with outstanding recorded harvest debt, a positive amount no greater than that debt, method/date, and key. Active status is not required for settling archived farmers. Same key/same canonical request returns the existing payment in its current state; same key/different request is a conflict. |
| `complete_farmer_payment(payment_id)` | Lock the payment and all eligible outstanding harvests in the shared financial row-lock order in section 3; re-read and validate. Automatically allocate the full amount by FIFO (`harvest_date`, `stock_effective_at`, UUID ascending), across the same farmer's recorded harvests, without exceeding adjusted outstanding balances. Active farmer status is not required. Complete and audit atomically. A retry on a completed payment returns its existing allocation result; never create duplicate allocations. |
| `create_draft_farmer_payment_reversal(..., idempotency_key)` | Validate a completed payment, reversal kind, reason, date and key. Same key/same request returns the existing reversal in its current state; different payload conflicts. |
| `complete_farmer_payment_reversal(reversal_id, allocations)` | Require the explicit `can_authorize_farmer_payment_reversal` capability assigned only to Bu Tuti. Pre-read target IDs, then follow the shared financial row-lock order in section 3 (harvests, payments, reversals, original allocations, reversal allocations); re-read and validate under lock. Require allocation-reversal sum exactly equal reversal amount; require each original allocation belongs to the payment and cumulative completed reversal does not exceed it. Complete atomically. Retry of an identical completed request returns its result; changed payload conflicts. |
| `void_draft_farmer_payment(payment_id)` / `void_draft_farmer_payment_reversal(reversal_id)` | Void only unallocated drafts. Completed transactions are immutable and can be offset only through a new reversal; no direct deletion or reopening. |
| `create_draft_sale(...)` | Validate quantity, nonnegative price, required zero-price reason, buyer name/phone, payment method or credit-sale state, and date. Leave `stock_effective_at` NULL because stock has not left. Does not reserve or reduce stock. |
| `approve_credit_sale(sale_id)` | Require the explicit `can_approve_credit_sale` capability assigned only to Bu Tuti; record the authenticated approver and database timestamp. Do not treat role membership as credit approval. |
| `complete_sale(sale_id, confirmed_stock_effective_at)` | Complete only at physical handoff. Bu Tuti confirms the actual handoff date/time. Require an authenticated active profile with explicit `can_confirm_sale_handoff`; role alone is insufficient and future users do not inherit permission. Require Bu Tuti's recorded approval first when `is_credit_sale` is true. Require a non-NULL actual timestamp separate from draft/record creation timestamps; past handoffs require their actual local time and future/planned times are rejected. Acquire stock lock before row locks, assign sequence, validate sale-date/WIB-date match and running balance immediately before the chronological position, then complete and audit atomically. |
| `void_sale(sale_id, reason)` | Acquire stock lock. Draft may be voided; a completed sale may be voided only as a correction under policy. Recompute every later chronological balance after removal; reject negative prefixes. A physical return uses an `in` adjustment. Voided is terminal. |
| `create_draft_inventory_adjustment(...)` | Validate direction/reason, positive kg, business date, correction notes and effective-time rules; create draft only. |
| `post_inventory_adjustment(adjustment_id)` | Acquire stock lock before row locks; assign sequence; validate opening-stock uniqueness, chronology and all later running balances; post and audit atomically. |
| `void_inventory_adjustment(adjustment_id, reason)` | Acquire stock lock, allow only an effective posted event, recompute all later balances with it removed, reject any negative prefix, then void and audit atomically. Draft voiding is a separate draft transition. |
| `create_draft_payroll(...)`, `mark_payroll_paid(payroll_id)`, `void_unpaid_payroll(payroll_id, reason)` | Validate month overlap with known employment dates, amount checks, uniqueness and transitions. The approved workflow is fixed monthly salary and one full payment per month; partial salary payments and advances are not allowed. Automatically prorate the final salary for an employee who leaves using calendar days, including archived employees. Archived employees may receive payroll for eligible months up to `employment_end_date`; existing due payroll can always be settled. Paid requires due and sets `paid_at`; only draft/due may be voided. No attendance or separate salary-deduction feature is implemented in release 1. |
| `record_payroll_correction(...)` | Record a separate positive or negative payroll adjustment. Lock the referenced payroll row and atomically record the original payroll reference, original amount, corrected amount or signed adjustment, mandatory reason, verified authorizing user, database correction timestamp, and audit history. Only an authenticated active profile with explicit `can_authorize_payroll_correction` may invoke it. Bu Tuti or Pak Dedi may authorize individually; no dual approval. Never use farmer-payment reversal tables or logic. The already-paid correction effect and salary-source/effective-date mechanism require formal approval before implementation. |
| `create_employee(...)`, `update_employee(...)`, `archive_employee(employee_id, employment_end_date)` | Active-manager-only CRUD without hard delete. Archive requires an end date valid against hire date, is terminal, and does not erase eligible payroll history. |
| `stock_as_of(business_date)` | Authenticated read-only closing balance through the next WIB midnight boundary, calculated from chronological non-voided events. Enforce caller access/RLS; no anonymous execution or result. |

### Status transitions

- Harvest: `record_harvest` creates `recorded`; only `void_harvest` may change `recorded` to `voided`; terminal after void.
- Farmer payment: `draft -> completed` or `draft -> voided`; completed payment is immutable. A separate reversal follows `draft -> completed` or `draft -> voided`; completed/voided reversal is terminal.
- Sale: `draft -> completed` through `complete_sale`; `draft -> voided` or eligible `completed -> voided` through `void_sale`; voided is terminal.
- Inventory adjustment: `draft -> posted` through `post_inventory_adjustment`; draft or posted -> voided through the controlled void function; voided is terminal.
- Payroll: `draft -> due -> paid`; draft/due may be voided; paid/voided are terminal. Paid-payroll corrections use a separate positive or negative adjustment record and audit trail, not farmer-payment reversals. The effect on an already-paid payroll record awaits formal approval; no correction effect is assumed.
- Farmer/employee: archive by setting `is_active = false`; employee archive records `employment_end_date`. Archived farmers can receive payment for existing debt; archived employees can receive eligible final/past payroll. Never cascade-delete history.

Direct clients must not update a transaction status to bypass these transitions.

## 6. RLS policy matrix and security requirements

Enable RLS on every exposed `public` table. Deny all `anon` access. Require an authenticated session and active profile. Ordinary operations require an explicitly granted permission under the Stage A role/permission matrix; Bu Tuti's initial role is confirmed as manager. Sale handoff and payroll correction require their explicit per-user capability, independent of role.

| Table | Read policy | Application writes | Delete |
|---|---|---|---|
| `user_profiles` | User may read only their own profile | No client insert/update, including role, active status, or capabilities | Denied |
| `farmers` | Authenticated active profile with an explicitly approved farmer-read permission; role assignments remain Stage A design | Farmer create/update/archive RPCs only | Denied |
| `harvests` | Authenticated active profile with an explicitly approved harvest-read permission | `record_harvest` / `void_harvest` / approved correction RPCs only | Denied |
| `harvest_financial_adjustments` | Same approved harvest/payment read permissions | Disabled until adjustment authority and overpayment treatment are approved | Denied |
| `farmer_payments` | Authenticated active profile with an explicitly approved payment-read permission | Draft creation/completion/void functions only | Denied |
| `farmer_payment_allocations` | Same approved farmer-payment read policy | `complete_farmer_payment` only | Denied |
| `farmer_payment_reversals` | Same approved farmer-payment read policy | Reversal drafts; completion requires explicit Bu Tuti-only capability | Denied |
| `farmer_payment_allocation_reversals` | Same approved farmer-payment read policy | `complete_farmer_payment_reversal` only, with explicit Bu Tuti-only capability | Denied |
| `sales` | Authenticated active profile with an explicitly approved sales-read permission | Draft/void functions; completion requires explicit `can_confirm_sale_handoff`; credit approval requires Bu Tuti-only capability | Denied |
| `inventory_adjustments` | Authenticated active profile with an explicitly approved inventory-read permission | Draft/post/void functions only | Denied |
| `employees` | Authenticated active profile with an explicitly approved employee-read permission | Employee create/update/archive RPCs only | Denied |
| `payroll` | Authenticated active profile with an explicitly approved payroll-read permission | Payroll functions only | Denied |
| `payroll_corrections` | Same approved payroll read policy | Proposed correction function only, with explicit individual Bu Tuti/Pak Dedi capability | Denied |
| `audit_logs` | Authenticated active profile with explicitly approved audit-read permission | Trigger/trusted database writer only | Denied |

### PostgreSQL schema, table and function privileges

- Revoke table privileges on exposed application schemas from `PUBLIC` and `anon`; do not grant any application privileges to `anon`.
- Grant `USAGE ON SCHEMA public` to `authenticated`, plus `SELECT` only on the application tables listed in the RLS matrix. RLS filters every read; `user_profiles` remains self-only and `audit_logs` manager-only.
- Grant no direct `INSERT`, `UPDATE`, or `DELETE` on any application table to `authenticated`. Route farmer/employee CRUD and all transaction/state changes through narrowly scoped RPCs. Trusted provisioning is an administrative path, not a browser grant.
- Revoke function `EXECUTE` from `PUBLIC` and `anon`, including PostgreSQL's default public function execution. Grant only the specific application RPCs and the minimum authorization-helper execution needed by authenticated RLS evaluation.
- Place authorization helpers in a non-exposed `private` schema; grant only the needed schema usage and helper execution, and do not list `private` in PostgREST's exposed schemas.
- Function ownership, grants and elevated table access belong to the dedicated `NOLOGIN` function owner described below, not the frontend or service-role key. Do not give the application table ownership or service-role credentials.

RLS remains enabled as defense in depth; hidden buttons are not security. A missing SQL grant is not replaced by an RLS policy, and a grant is not a replacement for RLS.

### Profile lookup without recursive RLS

The `user_profiles` read policy should use only `user_id = auth.uid()`; it must not query `user_profiles` to decide whether the same row is readable. Operational policies can call private helpers such as `private.current_active_manager_id()` or `private.current_user_has_capability(permission_code)` which look up `auth.uid()` and verify the active profile and, where needed, the explicitly granted capability.

The helper and mutation RPCs may require `SECURITY DEFINER` to perform the constrained profile lookup or write while direct table DML is revoked. Requirements:

- Own them with a dedicated `NOLOGIN` database role, not an application user or exposed service-role account. Give that owner only the minimum required object/table privileges; if it owns tables or bypasses RLS, treat the function body as privileged code and explicitly re-check `auth.uid()`, active profile, role, inputs, and state.
- Set a fixed safe `search_path` (prefer an empty path with fully qualified object names); do not use unsafe dynamic SQL.
- Revoke `EXECUTE` from `PUBLIC` and `anon`; grant only the needed functions to `authenticated`. Do not expose the private helper as a general PostgREST endpoint.
- Never trust a client-supplied role, actor ID, owner ID, or arbitrary context setting. No function may permit users to update their own role or active state.
- Keep RLS on every exposed table even when a controlled function has elevated execution privileges.

For any calculation view, use `security_invoker` behavior where supported, or enforce equivalent role checks; do not accidentally expose data through a view that bypasses table RLS.

## 7. Audit logging design

Use an `audit_logs` table with a UUID row key. Every application record, including each original and reversal allocation, has its own UUID primary key that can be stored in `record_id`.

| Column | Type | Constraints / purpose |
|---|---|---|
| `id` | `uuid` | PK |
| `actor_type` | `text` | NOT NULL; CHECK in `user`, `system` |
| `actor_user_id` | `uuid` | Nullable; actual authenticated actor UUID only |
| `actor_system` | `text` | Nullable; controlled system source label, not a made-up UUID |
| `action` | `text` | NOT NULL; CHECK in `INSERT`, `UPDATE`, `COMPLETE`, `VOID`, `ARCHIVE`, `POST`, `REVERSE` |
| `table_name` | `text` | NOT NULL; CHECK in the allow-list below |
| `record_id` | `uuid` | NOT NULL; UUID of the affected record |
| `occurred_at` | `timestamptz` | NOT NULL, database-generated |
| `before_values`, `after_values` | `jsonb` | Nullable; relevant changed fields only |

Exact actor consistency check:

- `(actor_type = 'user' AND actor_user_id IS NOT NULL AND actor_system IS NULL) OR`
- `(actor_type = 'system' AND actor_user_id IS NULL AND actor_system IN ('trusted_account_provisioning', 'trusted_database_maintenance'))`.

No sentinel/fabricated UUID is valid. `actor_user_id` deliberately has no cascading FK so audit attribution survives account deletion. The allowed `table_name` values are `user_profiles`, `farmers`, `harvests`, `harvest_financial_adjustments`, `farmer_payments`, `farmer_payment_allocations`, `farmer_payment_reversals`, `farmer_payment_allocation_reversals`, `sales`, `inventory_adjustments`, `employees`, `payroll`, and `payroll_corrections`. Validate that each record ID identifies a row in the named table in the trusted trigger/function; because this is polymorphic, there is no ordinary FK.

- For an authenticated user request, triggers/functions derive `actor_user_id` from the verified `auth.uid()` context; never accept it from the browser.
- For trusted provisioning/maintenance without a user JWT, record `actor_type = 'system'`, `actor_user_id = NULL`, and the matching allow-listed source. If a real human Auth UUID is independently verified, it may be recorded as a user actor; otherwise do not invent one. Provider dashboard activity without a database actor is cross-referenced to provider audit logs and is not represented as a fictitious database actor.
- Database triggers or the controlled RPC write the audit entry in the same transaction as the business change. Keep before/after values limited to relevant, non-secret fields; never store credentials or tokens.
- Enable RLS; deny `anon`; permit `SELECT` only to explicitly authorized active users under the Stage A permission matrix. Revoke ordinary application insert/update/delete privileges, and do not provide an application write policy. Audit rows are append-only for application users.

## 8. Remaining business decisions and technical limitations

### Remaining decisions and operational facts

**Confirmed project decisions**
- Separate Bu Tuti and Pak Dedi accounts; Pak Dedi is limited and may not inherit general-manager access.
- Rp35,000/kg is the selected starting default harvest price; individual harvest prices may differ.
- Future default-price changes require both Bu Tuti and Pak Dedi.
- Bu Tuti alone may correct unpaid harvest records; paid corrections use separate financial adjustments.
- Bu Tuti alone authorizes farmer-payment reversals; reversal types are `funds_returned` and `record_correction`.
- Credit sales require Bu Tuti approval, support installments, and accept cash or bank transfer settlements.
- Payroll is fixed-monthly with one full monthly payment, calendar-day final proration, separate positive/negative corrections, individual Bu Tuti or Pak Dedi correction authorization, Bu Tuti-controlled salary changes, and no first-release salary-deduction feature.
- Historical transactions may use backdated event dates/times; unknown times require manager review.

**Awaiting formal business approval**
1. Additional staff roles and exact named permissions.
2. Post-payment harvest adjustment authority and treatment when adjusted payable becomes less than amounts already paid.
3. Exact credit installment timing, allocation, settlement ledger structure, and reporting.
4. Salary source/effective dates and the effect of payroll corrections on already-paid payroll.

**Operational details at go-live**
1. Actual opening-stock quantity and count timestamp.
2. Assignment of the manager-review route for events whose actual time is unknown.

**Technical design items**
1. Validate the RLS and role/capability matrix, including separate user identities and Pak Dedi's limited capabilities.
2. Review `SECURITY DEFINER` ownership, fixed `search_path`, execute grants, and privileged function authorization.
3. Validate deterministic FIFO tie-breaking and preserve UUID and effective-time ordering.
4. Complete the audit trail design and test append-only behavior across every confirmed correction, reversal, settlement, and payroll adjustment.
### Confirmed operational rule requiring Stage A design

Bu Tuti confirms the actual handoff date and time when strawberries physically leave usable stock. The database must enforce an explicit per-user capability and preserve the effective timestamp separately from draft/record creation timestamps. Capability storage/grant design and timestamp validation are Stage A technical items, not pending business decisions. Future staff or manager accounts must not inherit this permission automatically.

Asia/Jakarta is confirmed. The technical design uses business `date` columns directly for local calendar dates and `timestamptz` for instants. Timestamp-derived daily/monthly reports must convert instants to `Asia/Jakarta` before grouping/filtering; payroll uses `payroll_month`.

### Stage A — Before SQL implementation

- Resolve mandatory business decisions still awaiting approval: staff permissions, post-payment harvest adjustments, credit installment settlements, and payroll correction/salary-source effects.
- Review the complete schema, relationships, constraints, and transaction rules.
- Complete the RLS and privilege design, including explicit per-user capabilities for sale handoff, Bu Tuti-only reversals/credit approval, individual payroll corrections, and two-person default-price changes.
- Review `SECURITY DEFINER` function design, ownership, fixed `search_path`, and execute grants.
- Validate the zero-price CHECK/reason rules and the confirmed opening-ledger boundary against the schema.
- Identify technical assumptions and critical unresolved risks. The shared stock sequence/advisory lock is a single-ledger design; multiple businesses or stock locations need a different isolation design.

Unresolved mandatory business decisions and critical design defects block SQL implementation. Stage B and Stage C tests do not.

### Stage B — After SQL implementation, in a test environment

- Validate RLS and grants; test `SECURITY DEFINER` functions and PostgREST access/execute permissions.
- Test concurrent stock updates, lock acquisition order, same-timestamp ordering, backdated stock calculations, and rollback.
- Test payment/reversal idempotency and transaction atomicity.
- Validate Asia/Jakarta timestamp conversion and date-boundary behavior.

### Stage C — Before production deployment

- Complete integration and security testing and user acceptance testing.
- Verify backup and recovery procedures.
- Confirm production configuration and deployment readiness.

These are specification documents only. No SQL or database objects were created or tested. Existing prototype screens do not yet capture backdated stock time or implement reversal/payroll workflows; browser code must preserve `bigint` values without lossy JavaScript `Number` conversion.

## 9. Final review

### Resolved findings

- **Stock chronology:** effective instants plus one lock-assigned shared sequence define ordering, including identical timestamps. Backdated inserts and voids validate all later running balances, not only daily closing totals.
- **Opening boundary:** the physically counted opening adjustment is the operational ledger origin. Earlier transactions are kept separately and cannot alter the operational ledger or opening count.
- **Same-time semantics:** sequence order is an administrative tie-breaker only and is not represented as evidence of physical event order.
- **Sale timing and authorization:** draft sales have NULL `stock_effective_at`; Bu Tuti confirms the actual physical handoff date/time. Completion requires an authenticated active profile with an explicit per-user capability, separate from record-creation timestamps and not inherited from a role.
- **Farmer payment reversals:** separate reversal and allocation-reversal tables, cumulative limits, net-paid/outstanding formulas, and immutable completed history are defined.
- **Archived farmer settlement:** archives block new harvest activity but do not prevent payment for existing recorded debt.
- **Document consistency:** this file is canonical; `SUPABASE_DATABASE_PLAN.md` has been reconciled to its IDs, statuses, reversal tables, and audit actor design.
- **Privileges:** schema usage, SELECT grants, no direct application DML, and narrow authenticated RPC execution are specified.
- **Archived employee payroll:** employee records are archived with an end date; eligible past/final payroll remains settleable, and final salary is automatically prorated using calendar days.
- **Payroll corrections:** correction records preserve the payroll reference, original/corrected amounts or signed adjustment, reason, authorizer, correction time, and audit history. Bu Tuti or Pak Dedi may authorize individually; no dual approval and no farmer-payment reversal reuse. The already-paid correction effect and salary source/effective dates remain awaiting formal approval.
- **Payroll settlement:** fixed monthly salary and one full payment per month are confirmed; partial salary payments and advances are excluded.
- **Payment retries:** unique idempotency keys protect draft creation; exact retries of completion return the prior result and changed payloads conflict.
- **Canonical idempotency requests:** payment and reversal fields and text normalization used to recognize same-key retries are enumerated.
- **Financial lock order:** payment completion, reversal completion, and harvest voiding acquire affected row locks in the same deterministic table/ID order and revalidate after locking.
- **Constraints:** row checks, foreign keys, unique indexes, triggers, and controlled-function rules are distinguished, including payroll `paid_at` and audit actor consistency.

### Remaining business decisions

The confirmed starting default, calendar-day proration, credit-sale approval, reversal rules, and unknown-time review process are not pending. Four mandatory implementation topics remain: staff permissions, post-payment harvest adjustments, credit installment settlements, and salary-source/payroll-correction effects. Opening-stock quantity and unknown-time manager routing are go-live operational details.

### Remaining technical risks

No Supabase/PostgreSQL deployment or concurrency/security tests have been run. These Stage B tests occur after SQL implementation in a test environment, not before SQL can be written. The browser must preserve `bigint` precision.

### Readiness

**Historical readiness conclusion:** At the time this specification was prepared, the project was not ready for SQL implementation. Migrations have since been created and applied locally. Unresolved business rules remain restrictions for their respective workflows.

Mandatory blockers remain because staff role/permission mapping, post-payment harvest adjustment rules, credit installment settlement, salary source/effective dates, and the already-paid payroll correction effect have not received their required formal approvals or final technical design.

The opening-stock quantity/count timestamp and unknown-time manager routing are operational go-live assignments, not blockers to documenting the schema. However, mandatory business decisions and the RLS/privileged-function design review remain unresolved.

Stage B and Stage C testing are not prerequisites for writing SQL. The conclusion above records the pre-implementation assessment and does not describe the current existence of migrations.
