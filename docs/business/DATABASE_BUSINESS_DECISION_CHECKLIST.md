# Dedy Strobery Manager — Database Business Decision Checklist

**Purpose:** Preserve the business decisions and approval boundaries used to design the database. This checklist is based on the canonical [DATABASE_TECHNICAL_SPECIFICATION.md](../database/DATABASE_TECHNICAL_SPECIFICATION.md); the [SUPABASE_DATABASE_PLAN.md](../database/SUPABASE_DATABASE_PLAN.md) is consistent with that specification.

> **Historical planning record:** This checklist was written before the current migrations. SQL implementation now exists under `supabase/migrations/`. Its pre-implementation readiness conclusion is historical; retain the listed business restrictions for workflows that remain unimplemented.

Confirmed decisions are recorded as settled. The owner or manager only needs to answer items marked pending. “Mandatory before SQL” means the database definition or required database operation depends on the answer. Some other decisions can wait until their feature is implemented, but not until that feature goes live.

## Decision status legend

- **Confirmed project decision:** Approved business rule; use this in the database design.
- **Awaiting formal business approval:** A topic is recognized but its exact rule or implementation choice must still be formally approved before its operation is enabled.
- **Unresolved business decision:** No approved rule exists yet; do not infer or implement a rule.
- **Operational detail at go-live:** A value or fact must be collected at go-live; it does not block the base schema if the technical design already accommodates it.
- **Technical design item:** Implementation detail that must be reviewed even though the underlying business decision is confirmed.

## Business decision checklist

### 1. Initial user and staff access

**Confirmed:** Bu Tuti and Pak Dedi have separate application accounts. Bu Tuti is the initial application user and has the `manager` role. Pak Dedi has limited, named permissions for the decisions and operations assigned to him; he does not have general-manager access.

Additional staff accounts are planned. Account creation is invitation-only, and public sign-up is disabled.

**Awaiting formal approval:** Which roles and permissions additional staff will receive.

**Confirmed limits:** The staff role and permission design must not infer permissions for sale handoff, farmer-payment reversals, credit sales, payroll corrections, harvest correction, or harvest-default-price approval from a `manager` role. Pak Dedi's account receives only his approved individual permissions.

**Why it matters:** Database authorization and RLS must enforce the approved permissions, regardless of which buttons are visible.

**Mandatory before SQL:** Bu Tuti's initial `manager` role is confirmed. **Yes** for permissions required by Sprint 1 operations and for any additional staff roles included in the initial implementation. Future staff can be staged, but must not receive permissions by inference.

### 2. Physical opening-stock count

**Confirmed process:** Physically count opening stock at go-live and use that count as the beginning of the operational stock ledger. Do not use the prototype's 45 kg.

**Why it matters:** Every later stock balance depends on the opening count. The prototype's 45 kg is sample data and must not be used as real stock.

**Operational detail at go-live:** The actual measured quantity and exact count timestamp will be recorded at go-live.

**Mandatory before SQL:** **No** for schema design; **yes before go-live** and before posting live stock movements.

### 3. Historical transactions before go-live

**Confirmed:** Use the physical opening count only for the operational ledger. Keep historical transactions separately; do not backfill them as live stock events or use them to change the opening count.

**Implementation note:** Pre-opening events are outside the live stock ledger and cannot affect its balances. How separate historical records are stored or reported is a technical scope detail; do not mix them into operational stock calculations.

### 4. Sale handoff time and authorization — confirmed

**Confirmed decision:** Bu Tuti confirms the actual handoff date and time when strawberries physically leave usable stock.

**Why it matters:** A draft sale does not reduce stock. The completed sale must use the actual physical handoff time; a planned time or draft-creation time could give an inaccurate stock balance.

Keep the actual `stock_effective_at` separate from draft creation and record creation timestamps. A database operation that completes a sale must require an authenticated user with an explicit permission to confirm the handoff. Bu Tuti is authorized; future staff or users with a manager role do not automatically receive this permission.

**Decision status:** Confirmed. The explicit per-user permission and timestamp validation belong in the Stage A design.

### 5. Farmer payment methods — confirmed

**Confirmed:** Farmer payments may use cash, bank transfer, or e-wallet.

**Why it matters:** The database validates the allowed method values, and reports may group payments by method.

Do not add an `other` method without further approval.

### 6. Farmer payment allocation — confirmed

**Confirmed:** Allocate automatically using FIFO: apply payment to the oldest outstanding harvest first, continuing to the next-oldest harvest until the payment is fully allocated.

**Why it matters:** Allocations determine each harvest's remaining balance and prevent paying more than the amount owed.

The database function must calculate and validate the allocations. A deterministic tie-break for harvests with the same harvest date is a Stage A technical detail and must not change the FIFO business rule.

### 7. Farmer payment reversals — confirmed

**Confirmed:** Bu Tuti alone approves farmer-payment reversals. The two allowed types are `funds_returned` and `record_correction`.

**Why it matters:** A reversal changes the farmer's net paid amount. The proposed design distinguishes money actually returned from a correction to an erroneous payment record; these must not be reported as the same cash event.

The reversal-completion function must require Bu Tuti's explicit authorization; do not grant reversal approval to all managers or staff. Keep a mandatory reason and distinguish cash actually returned from a record correction.

### 8. Harvest corrections and default price changes

**Confirmed:** Bu Tuti alone may correct an unpaid harvest record before any payment allocation. After a partial or full payment, do not rewrite the paid harvest history; record a separate financial adjustment.

Individual harvest records may use different prices. The selected starting default harvest price is Rp35,000/kg. Future default-price changes require approval from both Bu Tuti and Pak Dedi and apply only to future harvest entries.

**Why it matters:** Each harvest stores its own agreed price, and payable amounts are calculated from that recorded price. Changes after payment allocations can change the amount owed.

**Options and consequences:**
Future default changes apply only to new harvest entries; historical harvest prices remain unchanged. The separate financial-adjustment design must preserve payment history.

**Awaiting formal approval:** Authorization for post-payment financial adjustments and the treatment of an adjustment that would make adjusted payable less than an amount already paid.

**Mandatory before SQL:** Pre-allocation correction may be implemented as Bu Tuti-only. Post-payment adjustment functions are blocked until the adjustment and overpayment rules are approved.

### 9. Sale buyer, payment, and credit rules

**Confirmed:** Every sale requires buyer name and phone. Sale payment methods are cash and bank transfer. A credit sale requires Bu Tuti's approval and supports installment payments. Credit settlements accept cash and bank transfer only.

**Why it matters:** The current scope tracks strawberry sales by kilogram and reduces stock on completion. Buyer identity and payment collection affect reports and may require additional data.

**Unresolved:** Exact credit installment timing, allocation, overpayment treatment, and reporting structure. Zero-price sale handling and whether a sale is required to enter a settlement workflow are not separately specified.

**Technical constraint:** Do not invent a schedule or settlement ledger until the exact workflow receives formal approval.

**Mandatory before SQL:** **Yes** before implementing sale settlement and credit-receivable operations. Buyer fields and approved payment-method constraints are confirmed.

### 10. Monthly salary and payroll corrections

**Confirmed decisions:** Payroll uses a fixed monthly salary, with one full monthly payment. Partial salary payments and advances are not part of the approved workflow. Final salary uses calendar-day proration. Payroll corrections are separate positive or negative adjustments. Bu Tuti or Pak Dedi may individually authorize a payroll correction; both are not required. Salary changes are controlled by Bu Tuti. There is no separate salary-deduction feature in the first release.

**Why it matters:** The database must distinguish an original payroll payment from a later correction and preserve who authorized the change. The correction must not use farmer-payment reversal tables or logic.

The proposed payroll correction record must contain:
- Original payroll record reference.
- Original amount and corrected amount.
- Mandatory correction reason.
- Authorizing user (Bu Tuti or Pak Dedi, recorded from the authenticated identity).
- Database-generated correction timestamp.
- Audit history.

No additional approval by both people is required. Positive and negative corrections must preserve the original payroll and audit trail.

**Awaiting formal approval:** The exact salary source/effective-date mechanism and the effect of a payroll correction on an already-paid record.

**Unresolved:** No attendance-based calculation or deduction component is approved. Do not infer such rules in the first release.

**Mandatory before SQL:** **Yes** before implementing payroll correction records/functions or finalizing salary and deduction fields. The confirmed one-full-payment workflow excludes partial payments and advances.

**Awaiting formal approval:** Salary-source/effective dates and the effect of corrections on already-paid payroll.

### 11. Employee end date and final payroll

**Confirmed:** When an employee leaves, automatically prorate the fixed monthly salary for the final period using the employee's actual end date and calendar days.

**Mandatory before SQL:** **Yes** for payroll calculation; the final-period day-count basis must be approved first.

### 12. Zero-price harvests and sales — confirmed

**Confirmed:** Zero-price harvests and sales are allowed only with a mandatory reason.

**Why it matters:** This determines the database price and reason constraints.

The database must enforce a nonnegative price and require a nonblank reason whenever the price is zero.

### 13. Weight precision and farmer phone numbers — confirmed

**13a. Weight precision**

**Confirmed:** Store weights to 0.01 kg (two decimal places).

Use `numeric(10,2)` consistently for harvest, sale, and inventory-adjustment weights.

**13b. Farmer phone numbers**

**Confirmed:** Duplicate farmer phone numbers are allowed; warn the user about a possible duplicate but do not block saving.

Do not create a unique constraint on farmer phone numbers. Warning behavior is a UI requirement, not a database uniqueness rule.

### 14. Business scope — confirmed

**Confirmed:** The MVP serves this single business and may be expanded later.

Do not add tenant IDs for the MVP. Multi-business support later will require a deliberate schema and RLS migration.

### 15. Backdated stock events

**Confirmed:** Backdated stock events are allowed when entered with the actual event timestamp. Keep that effective timestamp separate from the record-creation timestamp.

Historical transactions are permitted using backdated event dates and times. Events with unknown actual times require manager review and may not be posted with an invented or silently substituted time.

**Why it matters:** Backdated sales, harvests, and adjustments can change later stock balances. A date alone cannot establish whether a sale occurred before or after a same-day harvest.

**Operational detail at go-live:** The manager-review and approval route must be assigned when permissions are provisioned.

**Mandatory before SQL:** Normal backdated-event behavior is confirmed. Unknown-time events may not bypass the manager-review requirement.

## Approval Status

### Decisions confirmed

- Bu Tuti and Pak Dedi have separate application accounts.
- Bu Tuti is the initial application user with the manager role; Pak Dedi has limited named permissions, not general-manager access.
- Additional staff accounts are planned; exact roles and permissions await formal approval.
- Invitation/trusted account creation only; public sign-up is disabled.
- Actual farmer payments, including partial payments, must be tracked.
- Physically count opening stock at go-live; the prototype's 45 kg is not real stock.
- Use the opening count only for the operational ledger; keep historical transactions separately.
- Historical transactions are permitted with backdated event dates and times; unknown actual times require manager review.
- Harvest prices are recorded per harvest and individual harvests may use different prices.
- The starting default harvest price is Rp35,000/kg.
- Future default-price changes require both Bu Tuti and Pak Dedi and do not alter historical prices.
- Bu Tuti alone may correct unpaid harvest records before allocation; paid harvest corrections use separate financial adjustments.
- Farmer payment methods are cash, bank transfer, and e-wallet; payment allocation is automatic FIFO.
- Bu Tuti alone approves farmer-payment reversals; allowed reversal types are funds returned and record correction.
- Initial sales are strawberries measured in kilograms.
- Each sale requires buyer name and phone; sale payment methods are cash and bank transfer.
- Credit sales require Bu Tuti's approval, support installment payments, and settle in cash or bank transfer only.
- Zero-price sales are permitted only with a mandatory reason.
- Payroll is monthly.
- Payroll uses a fixed monthly salary and one full payment per month; partial salary payments and advances are not part of the approved workflow.
- Final salary is automatically prorated by calendar days when an employee leaves.
- Payroll corrections are separate positive or negative adjustments.
- Bu Tuti or Pak Dedi may individually authorize payroll corrections; salary changes are controlled by Bu Tuti.
- There is no separate salary-deduction feature in the first release.
- Zero-price harvests and sales are allowed with a mandatory reason.
- Weight precision is 0.01 kg; duplicate farmer phone numbers are allowed with a warning.
- Farmers and employees are archived, preserving transaction history.
- The MVP is single-business and may be expanded later.
- Backdated stock events are allowed with the actual event timestamp, separate from record-creation time.
- Business reporting uses Asia/Jakarta (WIB).
- Bu Tuti confirms the actual handoff date and time when strawberries physically leave usable stock.
- Bu Tuti or Pak Dedi may each authorize a payroll correction; both are not required. Correction records must retain the original payroll reference, original amount, corrected amount, mandatory reason, authorizing user, correction timestamp, and audit history.

### Decisions awaiting formal approval or unresolved

- **Awaiting formal business approval:** Additional staff roles and permissions, including exact named capabilities.
- **Awaiting formal business approval:** Authorization and balance/overpayment treatment for post-payment harvest financial adjustments.
- **Awaiting formal business approval:** Exact credit installment timing, allocation, settlement-ledger structure, and reporting.
- **Awaiting formal business approval:** Effect of payroll corrections on already-paid payroll and the salary-source/effective-date mechanism.
- **Unresolved:** Rules for attendance, salary deductions, and other payroll components are out of scope; no such feature is approved for the first release.
- **Operational detail at go-live:** Actual opening-stock quantity and count timestamp.
- **Operational detail at go-live:** Assignment of the manager-review route for events whose actual timestamp is unknown.

### Technical validation items

- Validate the documented deterministic same-date FIFO tie-break (`harvest_date`, `stock_effective_at`, UUID) without changing the confirmed FIFO business rule.

### Implementation stages and technical validation

#### Stage A — Before SQL implementation

- Confirm all mandatory business decisions that affect schema, constraints, and operations.
- Review schema, relationships, constraints, and transaction rules.
- Complete the RLS and privilege design.
- Review `SECURITY DEFINER` function design, ownership, and fixed `search_path` requirements.
- Design explicit per-user sale-handoff, farmer-payment reversal, credit-sale, and payroll-correction capabilities, plus the two-person default-price approval flow; do not infer permissions from roles.
- Identify technical assumptions and unresolved risks, including payroll correction semantics.

#### Stage B — After SQL implementation, in a test environment

- Validate RLS and grants.
- Test `SECURITY DEFINER` functions.
- Test concurrent stock updates and row locking.
- Test payment and reversal idempotency.
- Test transaction rollback.
- Test backdated stock calculations.
- Validate Asia/Jakarta timestamp and date-boundary behavior.
- Test PostgREST access and execution permissions.

#### Stage C — Before production deployment

- Complete integration and security testing.
- Complete user acceptance testing.
- Verify backup and recovery procedures.
- Confirm production configuration and deployment readiness.

Stage B and Stage C tests are not prerequisites for writing SQL. Unresolved mandatory business decisions and critical design defects block SQL implementation. Stage B must pass before production readiness; Stage C must pass before deployment.

**Historical readiness conclusion:** At the time this checklist was prepared, the project was not ready for SQL implementation. Migrations have since been created and applied locally; unresolved decisions below remain restrictions for their corresponding workflows, not a statement that SQL does not exist.

**Mandatory blockers**
- The exact post-payment harvest adjustment rules and overpayment handling remain awaiting formal approval.
- The credit-installment settlement workflow remains awaiting formal approval, including how settlements are recorded and reported.
- The salary-source/effective-date mechanism and already-paid payroll correction effect remain awaiting formal approval.
- Additional staff role and permission mapping remains pending. The RLS and privileged-function design must still be reviewed as a complete technical specification.

**Operational go-live blockers**
- The physical opening-stock quantity and count timestamp are not available until go-live.
- The manager-review route for events with unknown actual times must be assigned operationally.

**Current interpretation:** Do not treat this historical conclusion as current implementation status. The migrations exist; unresolved business decisions must continue to block only the affected workflows until formally resolved.
