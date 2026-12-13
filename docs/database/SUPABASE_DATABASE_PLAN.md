# Supabase Database Plan

**Status:** Historical planning summary aligned to the canonical [DATABASE_TECHNICAL_SPECIFICATION.md](./DATABASE_TECHNICAL_SPECIFICATION.md). It describes the pre-implementation state; migrations now exist under `../../supabase/migrations/`. Use the migrations and current root README for implementation status.

## 1. Scope and prototype data at the time of planning

At the time of planning, the project contained four standalone HTML screens using vanilla JavaScript, Tailwind from a CDN, and browser `localStorage`; no screen connected to Supabase. The descriptions in this section are historical, not the current application inventory.

| Screen | Current data and behavior |
|---|---|
| Login | Email/password fields with demo validation and a redirect; no actual authentication. |
| Beranda Dashboard | Sample stock (45 kg), harvest today (28 kg), farmer payment total (Rp980.000), farmer count (12), and sample harvest rows. Additional harvests/farmer counts are read from `localStorage`. |
| Data Petani | Farmer ID, name, phone, and address; add, edit, delete, and search currently use `localStorage`. |
| Input Panen | Farmer name, harvest date, weight, price per kg, and a calculated payment preview. Submitted samples store farmer name, date, weight, and total in `localStorage`. |

At that time there were no Sales, Employees, or Payroll screens. The database and application have since advanced; consult the current migrations and root README for implemented modules. The Stitch design system's warm cream/white surfaces, strawberry-red and leaf-green accents, readable Inter typography, and responsive layouts remain the design reference.

The dashboard's 45 kg is prototype data, **not an approved opening balance**. Do not seed that amount. Physically confirm actual on-hand stock and record the confirmed amount as the opening stock event before go-live.

## 2. Approved business decisions and open items

### Confirmed

- Bu Tuti is the initial user with the `manager` role. Additional staff accounts are planned; their roles and permissions remain undefined.
- Account creation is invitation/trusted provisioning only; public sign-up is disabled.
- Opening stock will be physically counted at go-live. Use that count as the operational ledger opening only; keep historical transactions separately. The prototype's 45 kg is not real stock.
- Farmer payments are actual cash, bank transfer, or e-wallet payments, including partial payments. Allocate automatically by FIFO.
- Farmer-payment reversals are approved by Bu Tuti only; types are `funds_returned` and `record_correction`.
- Harvest price is recorded per harvest. Harvest corrections before payment allocation are allowed; after partial payment use a separate financial adjustment. Future default-price changes require both Bu Tuti and Pak Dedi and do not alter historical prices.
- Initial sales are strawberry sales by kilogram. Every sale requires buyer name and phone. Methods are cash and bank transfer; credit sales require Bu Tuti's approval.
- Bu Tuti confirms the actual handoff date and time when strawberries leave usable stock. Backdated stock events are allowed with their actual event time, separate from record-creation time.
- Payroll is monthly, based on fixed monthly salary, with one full payment per month; partial salary payments and advances are excluded. Final salary is automatically prorated when an employee leaves.
- Bu Tuti or Pak Dedi may each authorize payroll corrections, without dual approval. Corrections preserve original payroll reference, original/corrected amounts, mandatory reason, authorizer, correction timestamp, and audit history; they do not reuse farmer-payment reversals.
- Zero-price harvests and sales are allowed only with a mandatory reason.
- Weight precision is 0.01 kg (`numeric(10,2)`). Duplicate farmer phone numbers are allowed with a warning.
- Farmers and employees are archived rather than deleted. Reporting uses Asia/Jakarta (WIB).
- The MVP is single-business and may be expanded later.

### Still pending

- Roles and explicit permissions for additional staff; how Pak Dedi's identity is provisioned for his approved individual authorizations.
- Whether Rp35.000/kg is the starting default price; until approved, require price per harvest explicitly.
- Physical opening-stock quantity and exact count timestamp (operational facts to record at go-live).
- Calendar-day versus working-day basis for final salary proration.
- Fixed-salary source/effective dates, deduction rules, and payroll-correction amount basis/effect on already-paid payroll.
- Exact credit/partial-sales settlement workflow, including zero-price sale settlement classification.
- How to handle backdated events when the actual event time cannot be established.
- Who may correct a harvest before allocation; authorization and overpayment/credit handling for post-payment financial adjustments.

### Provisional technical details

- Technical constraints, row-locking, idempotency, RLS, and controlled operations follow the canonical specification. They are proposals requiring Stage A design review, not new business decisions.
- Same-date FIFO uses a deterministic technical tie-break (`harvest_date`, `stock_effective_at`, UUID); this does not change automatic FIFO.

## 3. Recommended database schema

### Proposed conventions

- Use UUID primary keys for application records, `date` for business dates, and `timestamptz` for event/audit timestamps.
- Use `numeric(10,2)` for kilogram quantities, and `bigint` for whole-IDR amounts. Keep phone numbers as `text` to preserve leading zeroes and formatting.
- Enforce required fields, nonnegative prices, and a nonblank mandatory reason for zero-price harvests/sales. Maintain `updated_at` in the database.
- Calculate totals in PostgreSQL. Do not trust a total supplied by the browser.
- Do not physically delete farmers, employees, harvests, payments, sales, or inventory history; use archival or voiding rules.

### `user_profiles` — authorization profile for Supabase Auth

Contains application-level profile/role data only; passwords and authentication credentials remain in Supabase Auth.

| Column | Type | Constraints / purpose |
|---|---|---|
| `user_id` | `uuid` | Primary key and FK to `auth.users.id` |
| `display_name` | `text` | Required |
| `role` | `text` | Required; Bu Tuti's initial role is confirmed as `manager`; future staff role vocabulary is pending |
| `is_active` | `boolean` | Required, default `true`; trusted process only may deactivate |
| `can_confirm_sale_handoff` | `boolean` | Required, default `false`; explicitly assigned by trusted provisioning, never inferred from role |
| `can_authorize_payroll_correction` | `boolean` | Required, default `false`; explicitly assigned to authorized users, never inferred from role |
| `can_authorize_farmer_payment_reversal` | `boolean` | Required, default `false`; trusted grant to Bu Tuti only |
| `can_approve_credit_sale` | `boolean` | Required, default `false`; trusted grant to Bu Tuti only |
| `can_approve_harvest_price_default_change` | `boolean` | Required, default `false`; trusted grants to Bu Tuti and Pak Dedi |
| `created_at` | `timestamptz` | Required, default current time |

Only a trusted provisioning path may insert a profile or change its role, active state, or per-user capability grants. A user must not be able to promote, reactivate, self-provision, or grant themselves capabilities through the client.

### `farmers`

| Column | Type | Constraints / purpose |
|---|---|---|
| `id` | `uuid` | Primary key |
| `name` | `text` | Required |
| `phone` | `text` | Required; duplicates allowed, with an application warning and no unique constraint |
| `address` | `text` | Required |
| `is_active` | `boolean` | Required, default `true`; set false to archive |
| `created_at`, `updated_at` | `timestamptz` | Required |

### `harvests`

One row represents a farmer's harvest and the agreed price for that specific entry.

| Column | Type | Constraints / purpose |
|---|---|---|
| `id` | `uuid` | Primary key |
| `farmer_id` | `uuid` | Required FK to `farmers.id`, `ON DELETE RESTRICT` |
| `harvest_date` | `date` | Required business date |
| `weight_kg` | `numeric(10,2)` | Required, greater than zero |
| `price_per_kg_idr` | `bigint` | Required, nonnegative; no database default until proposed Rp35.000/kg is confirmed |
| `zero_price_reason` | `text` | Required and nonblank when price is zero |
| `status` | `text` | Required; `recorded` or `voided` |
| `stock_effective_at` | `timestamptz` | Required when recorded; instant fruit physically became available |
| `stock_event_order` | `bigint` | Required when recorded; UNIQUE; assigned from the shared database sequence under the stock lock |
| `notes` | `text` | Optional |
| `created_at`, `updated_at` | `timestamptz` | Required |

Rp35.000/kg is a proposed starting default, not approved for use until confirmed. Until then, require an explicit price for each harvest. Once recorded, retain that harvest's own unit price. A future default change requires separate approvals from Bu Tuti and Pak Dedi and applies only to future harvests. Calculate payable in PostgreSQL as `round(weight_kg * price_per_kg_idr)` IDR. Never accept a client-calculated payable as authoritative.

Harvest corrections before any payment allocation are allowed through a controlled, audited operation; the specific users who may make those corrections remain pending. After payment allocation, preserve the original harvest and use a separate financial adjustment.

### `harvest_financial_adjustments`

Append-only payable adjustment ledger; it is not a payment or payment reversal.

| Column | Type | Constraints / purpose |
|---|---|---|
| `id` | `uuid` | Primary key |
| `harvest_id` | `uuid` | Required FK to `harvests.id`, `ON DELETE RESTRICT` |
| `amount_delta_idr` | `bigint` | Required, nonzero; positive increases payable, negative decreases it |
| `reason` | `text` | Required, nonblank |
| `recorded_by_user_id` | `uuid` | Required FK to `user_profiles.user_id`, derived from verified caller |
| `created_at` | `timestamptz` | Required, database-generated |

Authorization and treatment of adjustments that reduce payable below amounts already paid remain pending; do not enable the adjustment function until approved.

### `farmer_payments`

Represents an actual payment to a farmer, distinct from the amount owed for recorded harvests.

| Column | Type | Constraints / purpose |
|---|---|---|
| `id` | `uuid` | Primary key |
| `farmer_id` | `uuid` | Required FK to `farmers.id`, `ON DELETE RESTRICT` |
| `payment_date` | `date` | Required business date the payment was made |
| `amount_idr` | `bigint` | Required, greater than zero |
| `payment_method` | `text` | Required; `cash`, `bank_transfer`, or `e_wallet` |
| `status` | `text` | Required; `draft`, `completed`, or `voided` |
| `idempotency_key` | `uuid` | Required and unique; identifies the trusted create request |
| `notes` | `text` | Optional |
| `created_at`, `updated_at` | `timestamptz` | Required |

Payment allocation rows are created atomically when a payment is completed; only completed payment allocations count toward farmer balances. Completed payments remain immutable. Corrections use the separate reversal tables below; `funds_returned` records actual returned money and `record_correction` does not claim cash was returned.

### `farmer_payment_allocations`

Allocates a payment amount to a harvest. Supports one payment paying several harvests and several partial payments paying one harvest.

| Column | Type | Constraints / purpose |
|---|---|---|
| `id` | `uuid` | Primary key; used by audit `record_id` |
| `payment_id` | `uuid` | Required FK to `farmer_payments.id`, `ON DELETE RESTRICT` |
| `harvest_id` | `uuid` | Required FK to `harvests.id`, `ON DELETE RESTRICT` |
| `amount_idr` | `bigint` | Required, greater than zero |
| `created_at` | `timestamptz` | Required |

Use `UNIQUE (payment_id, harvest_id)` so a payment has at most one allocation row per harvest; another payment can still make a further partial allocation to the same harvest.

### `farmer_payment_reversals`

Records actual funds returned or correction of an erroneous completed payment record. It never edits or deletes the original completed payment.

| Column | Type | Constraints / purpose |
|---|---|---|
| `id` | `uuid` | Primary key |
| `payment_id` | `uuid` | Required FK to `farmer_payments.id`, `ON DELETE RESTRICT` |
| `reversal_date` | `date` | Required business date |
| `amount_idr` | `bigint` | Required, greater than zero |
| `reversal_kind` | `text` | Required; CHECK in `funds_returned`, `record_correction` |
| `payment_method` | `text` | `cash`, `bank_transfer`, or `e_wallet` required for funds returned; must be NULL for record correction |
| `reason` | `text` | Required |
| `status` | `text` | Required; `draft`, `completed`, or `voided` |
| `idempotency_key` | `uuid` | Required and unique |
| `created_at`, `updated_at` | `timestamptz` | Required |

### `farmer_payment_allocation_reversals`

Allocates a reversal to original completed allocations; supports multi-allocation and partial reversals.

| Column | Type | Constraints / purpose |
|---|---|---|
| `id` | `uuid` | Primary key |
| `reversal_id` | `uuid` | Required FK to `farmer_payment_reversals.id`, `ON DELETE RESTRICT` |
| `allocation_id` | `uuid` | Required FK to `farmer_payment_allocations.id`, `ON DELETE RESTRICT` |
| `amount_idr` | `bigint` | Required, greater than zero |
| `created_at` | `timestamptz` | Required |

Use `UNIQUE (reversal_id, allocation_id)`. A controlled function verifies payment ownership and ensures cumulative completed reversals do not exceed the original allocation.

### `sales`

Initial scope: strawberry sales by kg; no product catalog or multi-product model.

| Column | Type | Constraints / purpose |
|---|---|---|
| `id` | `uuid` | Primary key |
| `sale_date` | `date` | Required business date |
| `quantity_kg` | `numeric(10,2)` | Required, greater than zero |
| `price_per_kg_idr` | `bigint` | Required, nonnegative; zero requires nonblank `zero_price_reason` |
| `zero_price_reason` | `text` | Required and nonblank when price is zero |
| `buyer_name` | `text` | Required, nonblank |
| `buyer_phone` | `text` | Required, nonblank |
| `payment_method` | `text` | `cash` or `bank_transfer`; NULL only for an approved credit sale or zero-price non-credit sale |
| `is_credit_sale` | `boolean` | Required, default `false` |
| `credit_approved_by_user_id` | `uuid` | Required for credit sales; verified Bu Tuti profile |
| `credit_approved_at` | `timestamptz` | Required for credit sales; database-generated |
| `status` | `text` | Required; `draft`, `completed`, or `voided` |
| `stock_effective_at` | `timestamptz` | Required when completed; actual instant fruit leaves usable stock, confirmed by Bu Tuti; separate from draft/record creation timestamps |
| `stock_event_order` | `bigint` | Required when completed; UNIQUE; assigned from shared sequence under stock lock |
| `notes` | `text` | Optional |
| `created_at`, `updated_at` | `timestamptz` | Required |

Calculate sale total in PostgreSQL as `round(quantity_kg * price_per_kg_idr)`. Credit approval requires Bu Tuti's explicit per-user capability. The exact credit/partial-settlement workflow is pending; no payment ledger or installment behavior is assumed. A `draft` is not posted and does not affect stock; a `completed` sale is posted and reduces stock; a `voided` sale is retained for history and excluded from stock and sales totals. Zero-price sales require a reason; their settlement classification remains pending.

### `inventory_adjustments`

Records stock events not already represented by a harvest or sale. Use for the confirmed opening stock, spoilage, damaged strawberries, returns, and corrections.

| Column | Type | Constraints / purpose |
|---|---|---|
| `id` | `uuid` | Primary key |
| `movement_date` | `date` | Required business date |
| `direction` | `text` | Required; `in` or `out` |
| `reason` | `text` | Required; `opening_balance`, `spoilage`, `damage`, `return`, `correction` |
| `quantity_kg` | `numeric(10,2)` | Required, greater than zero |
| `status` | `text` | Required; `draft`, `posted`, or `voided` |
| `stock_effective_at` | `timestamptz` | Required when posted; instant stock changes |
| `stock_event_order` | `bigint` | Required when posted; UNIQUE; assigned from shared sequence under stock lock |
| `notes` | `text` | Optional; record context for corrections |
| `created_at`, `updated_at` | `timestamptz` | Required |

Direction/reason row checks: `opening_balance` is `in`; `spoilage` and `damage` are `out`; `return` is `in` only for usable returned fruit; `correction` may be either direction and requires nonblank notes. The opening balance must be entered only after physical confirmation. Do not enter 45 kg based on the prototype.

### `employees`

| Column | Type | Constraints / purpose |
|---|---|---|
| `id` | `uuid` | Primary key |
| `full_name` | `text` | Required |
| `phone` | `text` | Optional |
| `position` | `text` | Optional |
| `hire_date` | `date` | Optional |
| `employment_end_date` | `date` | Optional while active; required by archive function; last eligible employment date |
| `is_active` | `boolean` | Required, default `true`; set false to archive |
| `created_at`, `updated_at` | `timestamptz` | Required |

An employee record is not an Auth login account unless that access is separately approved. The archive function requires a valid end date, sets `is_active = false`, and does not permit reactivation; eligible payroll history remains settleable.

### `payroll`

One row per employee per calendar month.

| Column | Type | Constraints / purpose |
|---|---|---|
| `id` | `uuid` | Primary key |
| `employee_id` | `uuid` | Required FK to `employees.id`, `ON DELETE RESTRICT` |
| `payroll_month` | `date` | Required; must be the first day of its month |
| `gross_amount_idr` | `bigint` | Required, non-negative |
| `deductions_idr` | `bigint` | Required, default zero; between zero and gross |
| `status` | `text` | Required; `draft`, `due`, `paid`, or `voided` |
| `paid_at` | `timestamptz` | Required exactly when status is `paid`; otherwise NULL |
| `notes` | `text` | Optional |
| `created_at`, `updated_at` | `timestamptz` | Required |

Enforce one non-voided payroll per employee and month with a unique constraint/index on (`employee_id`, `payroll_month`) for records whose status is not `voided`. This preserves voided history while allowing a corrected replacement. Calculate net as `gross_amount_idr - deductions_idr`; do not store an independently editable net amount. A payroll month is eligible if its calendar period overlaps known inclusive hire/end dates. Final salary is automatically prorated when an employee leaves; calendar-day versus working-day calculation remains pending. Archiving does not block eligible past/final payroll.

The approved workflow is a fixed monthly salary and one full payment per month; partial salary payments and advances are excluded. `paid` means the full net amount has been paid.

### `payroll_corrections`

Proposed append-only correction record separate from farmer-payment reversals:

| Column | Type | Constraints / purpose |
|---|---|---|
| `id` | `uuid` | Primary key |
| `payroll_id` | `uuid` | Required FK to `payroll.id`, `ON DELETE RESTRICT` |
| `original_amount_idr` | `bigint` | Required, non-negative |
| `corrected_amount_idr` | `bigint` | Required, non-negative |
| `correction_reason` | `text` | Required, nonblank |
| `authorized_by_user_id` | `uuid` | Required FK to `user_profiles.user_id`; must equal the verified caller |
| `corrected_at` | `timestamptz` | Required, database-generated |
| `created_at` | `timestamptz` | Required, database-generated |

Audit every correction. Bu Tuti or Pak Dedi may authorize individually; both are not required. Authorization is enforced through explicit per-user permission, not a general manager role. The amount basis and whether the record updates the operative payroll amount or represents a separate adjustment remain pending business/technical design; do not infer them or reuse farmer-payment reversal tables.

## 4. Relationships, constraints and indexes

- `auth.users` **1 : 1** `user_profiles`.
- `farmers` **1 : many** `harvests`.
- `harvests` **1 : many** `harvest_financial_adjustments`; adjustments change payable, not cash paid.
- `farmers` **1 : many** `farmer_payments`.
- `farmer_payments` **1 : many** `farmer_payment_allocations`; `harvests` **1 : many** allocations. This join supports both multi-harvest payments and partial payments.
- `farmer_payments` **1 : many** `farmer_payment_reversals`; reversals **1 : many** allocation reversals; original allocations **1 : many** allocation reversals.
- `employees` **1 : many** `payroll` rows.
- `payroll` **1 : many** `payroll_corrections` rows.
- `sales` and `inventory_adjustments` are independent stock movements. A sale is represented once in `sales`; do not create an extra stock-out adjustment for that sale.

Use `ON DELETE RESTRICT` for financial and historical foreign keys. Archive farmers/employees and void transaction records instead of hard-deleting them. Proposed indexes: `harvests(farmer_id, harvest_date)`, `harvests(status, harvest_date)`, `harvest_financial_adjustments(harvest_id, created_at)`, `farmer_payments(farmer_id, payment_date)`, `farmer_payment_allocations(harvest_id)`, `farmer_payment_reversals(payment_id, reversal_date)`, `farmer_payment_allocation_reversals(allocation_id)`, `sales(status, sale_date)`, `inventory_adjustments(status, movement_date)`, `payroll(employee_id, payroll_month)`, and `payroll_corrections(payroll_id, corrected_at)`. Primary/unique keys also provide their own indexes.

The canonical specification distinguishes row `CHECK`s (positive weights/amounts, nonnegative prices and zero-price reasons, status vocabularies, payment methods, payroll month/paid_at, sale buyer/credit fields, reversal kind/method, employee date/archive integrity, and inventory direction/reason), foreign keys, unique/partial unique indexes, triggers, and cross-row rules enforced only by controlled functions. Profile roles are assigned only by trusted provisioning; Bu Tuti's initial `manager` role is confirmed, with additional staff permissions pending.

This design assumes one family business and does not add a `business_id`. Add tenant scoping before implementation if multiple businesses may share the same Supabase project.

## 5. Payment, payroll and stock calculations

### Farmer payment balances

For each `recorded` harvest:

`harvest payable IDR = round(weight_kg × price_per_kg_idr)`

For a harvest:

`gross paid IDR = sum(completed original allocation amounts)`

`reversed IDR = sum(completed allocation-reversal amounts)`

`net paid IDR = gross paid IDR − reversed IDR`

`adjusted payable IDR = harvest payable IDR + sum(financial adjustment deltas)`

`outstanding IDR = adjusted payable IDR − net paid IDR`

Draft payments/reversals do not affect balances; voided records remain history but are excluded. Payment completion automatically allocates the complete payment amount by FIFO across the farmer's recorded harvests with outstanding balances, ordered by `harvest_date`, `stock_effective_at`, and UUID ascending. Reject amounts greater than total outstanding. A completed payment must allocate exactly its header amount to same-farmer harvests. A completed reversal must allocate exactly its amount to original payment allocations; cumulative reversal cannot exceed each original allocation. Only Bu Tuti may complete a reversal. `funds_returned` means actual money was received back; `record_correction` means the completed payment entry was erroneous and does not claim cash came back. Reports distinguish the two.

Allocation limits involve cross-row sums, so row `CHECK`s alone are insufficient. Controlled functions lock affected payment/reversal/allocation/harvest rows in deterministic order and complete the operation atomically. Archived farmers may receive payment for outstanding recorded harvests; archival blocks new harvests. A harvest can be voided only after its net paid amount is zero and original completed allocations are fully reversed.

For idempotent creation, compare exact canonical fields while excluding the idempotency key, authenticated actor context, generated IDs and timestamps. Payment fields: `farmer_id`, `payment_date`, `amount_idr`, `payment_method`, and `notes`. Reversal fields: `payment_id`, `reversal_date`, `amount_idr`, `reversal_kind`, `payment_method`, and `reason`. Trim text and normalize empty optional text to NULL before comparison. Same key/same fields returns the existing record in its current state; same key/different fields conflicts. Payment completion computes FIFO allocations inside the database and accepts no allocation payload; a retry returns the saved result. Reversal completion retries must use the same allocation-reversal set; changed sets conflict.

Payment completion, reversal completion, and harvest voiding share this row-lock order, sorting UUIDs ascending within each table: (1) affected harvests, (2) parent farmer payments, (3) farmer payment reversals, (4) original payment allocations, (5) allocation reversals. Read candidate IDs without locks, acquire locks in that order, then re-read and validate. Harvest voiding also takes the stock advisory lock before row locks; payment/reversal completion never takes that stock lock. A deadlock/serialization error rolls back and retries the full operation.

For period reporting, distinguish harvest accruals (filtered by `harvest_date`) from disbursements (filtered by `payment_date`), and report returned funds separately by `reversal_date`. An as-of outstanding balance is recorded harvest payable through the report date, less completed original allocations through that date, plus completed allocation reversals through that date—not just payments made in the same month as the harvest.

### Monthly payroll

`net payroll IDR = gross_amount_idr − deductions_idr`

The monthly unique key prevents duplicate non-voided payroll for an employee and month. The approved workflow is fixed monthly salary and one full payment per month; partial salary payments and advances are not allowed. `paid` means the full monthly net amount has been paid in one payment. Payroll status and `paid_at` record settlement; salary source/effective dates and deduction rules remain pending.

Paid-payroll corrections use a separate proposed `payroll_corrections` record and audit trail, never farmer-payment reversal tables or logic. A dedicated `record_payroll_correction(...)` function must require an active profile with the explicit correction capability, lock the referenced payroll row, and write the correction and audit record atomically after correction semantics are approved. Bu Tuti or Pak Dedi may authorize individually, through an explicit per-user permission. The required correction record fields are defined in section 3. The amount basis and whether the correction changes the operative payroll amount or is a separate adjustment remain pending; do not implement a correction effect until approved.

### Asia/Jakarta reporting dates

Business dates such as `harvest_date`, `payment_date`, `reversal_date`, `sale_date`, and `movement_date` are stored as PostgreSQL `date` values: they represent the calendar date Bu Tuti records in WIB and are not converted between time zones. Event instants such as `created_at`, `paid_at`, `stock_effective_at`, and `occurred_at` use `timestamptz`; PostgreSQL stores an absolute instant and clients may display it in a different zone.

For daily reporting derived from timestamps, convert the instant to the business zone before extracting its date (conceptually, `occurred_at AT TIME ZONE 'Asia/Jakarta'`). For timestamp range filters, calculate the start and end of the WIB business day/month, then convert those local boundaries to instants. For stored business-date fields, filter directly by the `date`. Monthly payroll uses `payroll_month` (the first day of the WIB payroll month), not the UTC month of a timestamp.

### Chronological available stock

The physically confirmed opening-balance adjustment begins the operational stock ledger; its effective timestamp is the ledger origin. Stock events earlier than that origin are not accepted into the operational ledger; historical transactions remain separate and cannot alter the operational ledger or opening count. A balance before the ledger origin is unknown/unavailable, not zero.

Each recorded harvest, completed sale, and posted adjustment has an effective `timestamptz` and a database-assigned `stock_event_order`. Effective time means when stock physically changed, not when a backdated record was entered. The business date must match the effective instant's date in `Asia/Jakarta`. Contemporaneous events use database time; backdated events require an explicit local time. Future-effective events are rejected.

One shared database sequence assigns order while a transaction-level advisory lock is held. Each stock source table has a unique constraint on the sequence value; shared sequence generation and denied direct DML preserve global uniqueness. Events sort by `(stock_effective_at, stock_event_order)`. For identical timestamps, sequence order is a deterministic **administrative tie-breaker**, not evidence of physical event order. Backdated inserts and voids must be rejected if any later chronological running balance becomes negative.

`stock_effective_at` stays NULL while a sale is draft. **Confirmed:** Bu Tuti confirms the actual handoff date and time when strawberries physically leave usable stock. The completion request supplies that actual timestamp, separately from draft and record creation timestamps. A past handoff requires its actual WIB local time; planned/future times are not accepted. The sale's business date must match the actual event's WIB date. The database function requires an authenticated active profile with explicit `can_confirm_sale_handoff`; role alone is insufficient and future users do not inherit this permission.

`stock_as_of(D)` is the closing balance through midnight after WIB date `D`; it sums non-voided stock deltas in chronological order. Opening stock is included only after physical confirmation; the prototype's 45 kg is not assumed. Stock-changing functions take the same advisory lock before reading or writing and commit event/state/audit changes atomically. A browser read-then-write is never sufficient validation.

## 6. Authentication and RLS policies

### Account provisioning

- **Confirmed:** one initial user and invitation/trusted account creation only; disable public sign-up.
- Create the first Auth identity through Supabase's trusted administrator/invitation flow. Through that same trusted setup, add its `user_profiles` row with `is_active = true` and the confirmed `role = 'manager'`. Assign named capabilities through trusted provisioning only.
- Never let the browser create profiles, set roles, or activate accounts. Role/activation changes remain trusted administrative actions. Never expose a Supabase service-role/secret key in frontend code.
- The client may use only the Supabase publishable/anon key; RLS must protect every exposed table regardless of UI state.

### RLS policy baseline

Enable RLS on **every exposed `public` table**. Deny `anon` access. Require a valid authenticated session and active profile, then enforce explicit permissions under the Stage A role/permission matrix. Bu Tuti's initial `manager` role is confirmed; future staff roles and permissions remain pending. No named capability is inferred from a role.

| Table/data | Proposed authenticated policy |
|---|---|
| `user_profiles` | Read own profile only; no client insert/update/delete, including role, `is_active`, or per-user permission changes |
| `farmers` | Read according to explicitly assigned permission; create/update/archive through authorized RPCs; no hard delete |
| `harvests` | Read according to explicit permission; record/void through stock-locked functions |
| `harvest_financial_adjustments` | Read with approved harvest/payment permissions; writes disabled until adjustment authority and overpayment treatment are approved |
| `farmer_payments` | Read; draft/completion/void through payment RPCs |
| `farmer_payment_allocations` | Read; write through `complete_farmer_payment` only |
| `farmer_payment_reversals` | Read; drafts through authorized RPC; completion requires Bu Tuti-only capability |
| `farmer_payment_allocation_reversals` | Read; write through reversal completion only, requiring Bu Tuti-only capability |
| `sales` | Read according to explicit permission; draft/void through stock-locked functions; completion requires `can_confirm_sale_handoff`; credit approval requires Bu Tuti-only capability |
| `inventory_adjustments` | Read; draft/post/void through stock-locked functions |
| `employees` | Read; create/update/archive through manager RPCs |
| `payroll` | Read according to explicit permission; draft/pay/void through payroll functions |
| `payroll_corrections` | Same approved payroll read policy; create through correction function only, with explicit Bu Tuti or Pak Dedi permission |
| `audit_logs` | Read-only to explicitly authorized users; no direct client insert/update/delete |

Privileges are explicit as well as policy-based: revoke application table/function privileges from `PUBLIC` and `anon`; grant `USAGE ON SCHEMA public` and `SELECT` on exposed application tables to `authenticated`, with RLS filtering every row. Grant no direct `INSERT`, `UPDATE`, or `DELETE` to `authenticated`; use narrowly scoped RPCs and grant `EXECUTE` only on approved functions. RLS does not itself grant SQL privileges. A private authorization helper may receive only the schema usage and execute permission needed for policy evaluation; keep its schema out of PostgREST's exposed schemas. Function ownership and elevated access belong to a dedicated `NOLOGIN` role, never frontend credentials.

Policies must enforce these conditions in PostgreSQL; hiding frontend buttons is not security. Use fixed safe `search_path`, no unsafe dynamic SQL, explicit `auth.uid()`/active-profile checks, and revoke function execution from `PUBLIC`/`anon`. Trusted provisioning assigns sale-handoff, farmer-payment-reversal, credit-approval, payroll-correction, and default-price-approval capabilities only to the named authorized people. A manager role or any future role does not grant them automatically. Each sensitive function verifies its specific capability in addition to authentication and active-profile status.

To avoid recursive RLS on `user_profiles`, its own read policy should simply restrict rows to `user_id = auth.uid()` and must not query `user_profiles` again. Other table policies should call the restricted helper (or another trusted non-recursive authorization mechanism), not embed a self-query in a `user_profiles` policy. Do not use client-writable profile columns or user-editable metadata to grant roles.

Authentication is required for every application screen and every read/write of farmer, harvest, payment, sales, inventory, employee, payroll, payroll correction, and audit data. UI session checks provide navigation behavior; RLS is the database/API boundary.

## 7. Audit logging

Use the canonical specification's database-maintained `audit_logs` table for changes to profiles, farmers, harvests, harvest financial adjustments, payments and both allocation/reversal tables, sales, inventory adjustments, employees, payroll, and payroll corrections. Every application record ID is UUID, including allocations.

| Column | Type | Constraints / purpose |
|---|---|---|
| `id` | `uuid` | Primary key |
| `actor_type` | `text` | Required `user` or `system`; CHECK constraint |
| `actor_user_id` | `uuid` | Nullable; actual authenticated actor ID only; no cascading FK |
| `actor_system` | `text` | Nullable; system source allow-list; never a fabricated user ID |
| `action` | `text` | Required CHECK in `INSERT`, `UPDATE`, `COMPLETE`, `VOID`, `ARCHIVE`, `POST`, `REVERSE` |
| `table_name` | `text` | Required CHECK in the allow-list defined in the canonical specification |
| `record_id` | `uuid` | Required affected record ID |
| `occurred_at` | `timestamptz` | Required, database-generated event time |
| `before_values`, `after_values` | `jsonb` | Nullable; relevant changed fields only |

Actor consistency check: user actor requires non-NULL `actor_user_id` and NULL `actor_system`; system actor requires NULL `actor_user_id` and an allowed source (`trusted_account_provisioning` or `trusted_database_maintenance`). The allowed table names are `user_profiles`, `farmers`, `harvests`, `harvest_financial_adjustments`, `farmer_payments`, `farmer_payment_allocations`, `farmer_payment_reversals`, `farmer_payment_allocation_reversals`, `sales`, `inventory_adjustments`, `employees`, `payroll`, and `payroll_corrections`. Validate polymorphic `record_id` in a trusted trigger/function; it has no ordinary FK.

Database triggers or trusted functions append audit records in the same transaction as the business change. Derive a user actor from verified `auth.uid()`; do not accept client-supplied actor IDs or audit rows. For trusted operations without a JWT, record system type, NULL user ID, and the source label. Exclude credentials, tokens, and other secrets.

Enable RLS on `audit_logs`, deny `anon`, and grant read access only to authorized application users. Revoke ordinary application insert/update/delete privileges and define no client write policy. Audit history must be append-only for application users; trusted database administrators remain responsible for platform-level access.

Payroll corrections are readable under the payroll authorization policy and writable only through the dedicated correction function. Bu Tuti or Pak Dedi may authorize individually, enforced by an explicit per-user capability. Do not grant the capability to every user with a manager role. Their application identities, if required to invoke the function, must be provisioned through the trusted account process.

## 8. Decisions still requiring confirmation

The following are **unresolved**, not assumed:

1. Define roles and explicit permissions for additional staff; confirm secure provisioning for Pak Dedi's individual authorizations.
2. Confirm whether the proposed Rp35.000/kg starting default should be used. Until confirmed, each harvest must provide a price explicitly.
3. Record the physical opening-stock quantity and count timestamp at go-live; 45 kg is not real stock.
4. Choose calendar-day or working-day calculation for the automatically prorated final salary.
5. Define fixed-salary source/effective dates and deduction rules.
6. Define payroll-correction amount basis and how corrections affect already-paid payroll.
7. Define credit-sale and partial-sale settlement, including how payment is recorded and whether partial settlements are supported; zero-price sale settlement classification is included in this decision.
8. Define the handling process for backdated events when the actual event time is unknown.
9. Define who may correct harvests before allocation, authorization for post-payment financial adjustments, and treatment of an adjustment that would reduce payable below amounts already paid.

The actual opening count is a go-live operational fact, not a pre-SQL schema decision. Same-day FIFO tie-breaking is a technical validation item and is documented in section 5.

### Confirmed operational rule requiring Stage A design

Bu Tuti confirms the actual handoff date and time when strawberries physically leave usable stock. The sale function must require an explicit per-user permission and preserve the effective timestamp separately from draft/record creation timestamps. Permission design and timestamp validation are Stage A requirements, not pending business approval.

The timezone is confirmed as `Asia/Jakarta` and does not require further approval.

## 9. Implementation stages and boundary

### Stage A — Before SQL implementation

- Resolve business decisions required by the operations being implemented: additional staff permissions, starting default price, final-salary calculation basis, payroll correction semantics, credit/partial-sale settlement, unknown-time backdating, and harvest adjustment authority/limits.
- Review schema, relationships, constraints, and transaction rules.
- Complete the RLS and privilege design, including explicit per-user sale-handoff, Bu Tuti-only reversal/credit approval, individual payroll correction, and two-person default-price approval capabilities.
- Review `SECURITY DEFINER` function design, ownership, and fixed `search_path` requirements.
- Validate the zero-price constraints, confirmed opening-ledger boundary, FIFO tie-break, technical assumptions, and unresolved risks.

### Stage B — After SQL implementation, in a test environment

- Validate RLS and grants.
- Test `SECURITY DEFINER` functions.
- Test concurrent stock updates and row locking.
- Test payment and reversal idempotency.
- Test transaction rollback.
- Test backdated stock calculations.
- Validate Asia/Jakarta timestamp and date-boundary behavior.
- Test PostgREST access and execution permissions.

### Stage C — Before production deployment

- Complete integration and security testing.
- Complete user acceptance testing.
- Verify backup and recovery procedures.
- Confirm production configuration and deployment readiness.

Stage B and Stage C tests are not prerequisites for writing SQL. Unresolved mandatory business decisions and critical design defects block SQL implementation. Stage B must pass before production readiness; Stage C must pass before deployment.

This is documentation only. No HTML, CSS, or JavaScript was changed; no packages were installed; no Supabase project was accessed; no credentials, database objects, or migrations were created; and nothing was deployed.

## 10. Final review

### Resolved findings

- **Stock chronology:** the physically counted opening adjustment is the ledger origin; earlier transactions remain separate and cannot affect the operational ledger or opening count. `stock_event_order` deterministically breaks identical-time ties but does not claim physical ordering. Draft sales have no effective time; Bu Tuti confirms the actual physical handoff time, and sale completion requires explicit per-user permission.
- **Farmer payment reversals:** both documents define reversal headers and allocation reversals, amount/ownership limits, immutable completed history, and net-paid/outstanding calculations.
- **Archived farmer settlement:** new harvests require an active farmer; payments against existing outstanding harvests remain allowed after archive.
- **Schema alignment:** allocations use UUID primary keys and a unique `(payment_id, harvest_id)` pair; audit actors support verified users and trusted-system labels; inventory adjustments include draft status.
- **Privileges:** authenticated users receive explicit read grants subject to RLS; direct table DML is denied and approved RPC execution is narrowly granted.
- **Payroll and retries:** fixed monthly salary, one full payment per month, no partial salary payments/advances, automatic final-salary proration, and individual correction authorizers are confirmed. Calendar/working-day basis and correction amount/effect remain pending. Payroll corrections stay separate from farmer-payment reversals. Payment creation uses unique idempotency keys; payment completion computes FIFO allocation in the database.
- **Lock ordering:** payment completion, reversal completion, and harvest voiding use the same deterministic table/row order, with candidate IDs revalidated after locks.
- **Constraints:** the canonical specification defines checks, foreign keys, unique indexes, triggers, and cross-row controlled-function rules separately.

### Remaining business decisions

Only the nine items in section 8 remain pending or operationally outstanding. The confirmed decisions in section 2 are not pending. The physical opening count is a go-live fact; other unresolved items require owner/manager confirmation before their corresponding operations are implemented.

### Remaining technical risks

No Supabase/PostgreSQL deployment or concurrency/security tests have been run. These are Stage B validations after SQL exists in a test environment, not Stage A prerequisites. The prototype screens do not yet implement backdated stock times, reversals, or payroll; browser code must preserve `bigint` precision.

### Readiness

**Not ready for SQL implementation.** Stage A is incomplete because additional staff permissions, proposed starting price, final-salary calculation basis, payroll-correction semantics, sale settlement, unknown-time backdating, and harvest-adjustment authorization/limits remain unresolved, along with technical validation of the RLS/function design. Zero-price behavior and the operational opening-ledger boundary are confirmed. Stage B and Stage C tests are not required before SQL can be written.
