# Database and Application Readiness Assessment

**Assessment type:** Read-only implementation assessment

> **Historical snapshot:** This assessment describes an earlier prototype revision before the current Supabase client, protected application pages, and database migrations were added. Its module statuses and implementation conclusions are not current release status. The recorded reset result is historical evidence only; do not repeat it against a database containing records.

**Evidence boundary:** The local Supabase migration and clean `db reset` passed. `supabase/tests/foundation_audit.sql` passed against the local Supabase PostgreSQL database. Node tests, lint, build, and static checks passed. Frontend browser/Supabase end-to-end behavior was not executed.

## Executive summary

The Stitch frontend is a polished responsive prototype, but it is not yet a working Supabase application. Authentication is still demo-only, farmer and harvest data are stored in `localStorage`, and no frontend screen calls Supabase Auth or database RPCs.

The PostgreSQL foundation is substantially more complete than the frontend: it contains the core tables, constraints, controlled RPCs, RLS, audit support, stock ordering, FIFO structures, payroll salary history, and approval fields. However, several critical workflows require unresolved business decisions or behavioral validation before they can be treated as production-ready.

No module should be classified as fully working end-to-end yet.

## Module readiness

| Module | Classification | What exists | Evidence and gaps |
|---|---|---|---|
| Authentication | **Not implemented** | Login Stitch page; Supabase Auth schema exists in the platform; database `user_profiles` table exists | The login submit handler validates a demo email/password shape and redirects. It does not call `signInWithPassword`, create a session, verify `user_profiles`, or protect routes. No logout/session guard exists. |
| Dashboard | **Partially implemented** | Responsive stock summary, loading/error/empty states, recent harvest and stock transaction views, automatic local events | LocalStockLedger unit tests and static/dashboard tests exist. It is not connected to Supabase. It can display local prototype data only. Browser/Supabase tests are absent. |
| Farmers | **Partially implemented** | Add, edit, search, and prototype delete UI; localStorage persistence; desktop/mobile rendering | The UI is implemented without Supabase RPC calls. Delete is a hard browser-array deletion, conflicting with approved archive behavior. Duplicate-phone warning and server-side archive are absent. |
| Harvest | **Partially implemented** | Harvest form, calculation, local record storage, digital receipt, WhatsApp URL, print layout, and unit tests | It calculates and stores prototype harvest/receipt data in localStorage. It does not call `record_harvest`, use the server default, or pass `stock_effective_at`. Receipt/payment status is absent because no payment record exists, as intended. |
| Stock | **Partially implemented** | Local stock ledger, harvest/sale/adjustment transactions, negative-balance checks, 0.01 kg formatting, local auto-refresh | Unit tests cover local ledger calculations and Bu Tuti confirmation text. It does not use opening-stock RPCs, Supabase chronology, shared advisory locks, or actual authenticated identity. Opening stock remains intentionally unseeded. |
| Sales | **Partially implemented** | A dashboard dialog can record a prototype sale-like stock reduction after a checkbox; database sale table and RPC foundations exist | No real sales screen, buyer/phone capture, cash/bank-transfer selection, credit approval UI, or credit settlement ledger. The prototype checkbox is not trusted authentication. |
| Farmer payments | **Partially implemented** | Database payment, allocation, reversal, and reversal-allocation tables/functions exist | No frontend screen or RPC integration. FIFO behavior, reversal behavior, idempotency, and concurrent locking lack executed behavioral tests. |
| Employees | **Not implemented** | Database employee/salary-history/payroll foundations exist | No employee CRUD or archive screen. No Supabase RPC integration. |
| Payroll | **Partially implemented** | Database payroll, salary-history, calendar-day proration, and correction foundation exist | No payroll screen or RPC calls. Paid/draft/due transitions and salary splitting lack behavioral tests. Paid-payroll correction effects remain intentionally blocked. |
| Approvals | **Partially implemented** | Database capability flags and functions for credit approval, sale handoff, reversals, salary changes, and harvest-default dual approval | No Supabase account provisioning, identity setup, approval UI, or behavioral tests. Role/capability isolation is catalog-verified only. |
| Adjustments | **Partially implemented** | Local stock adjustment dialog; database inventory draft/post/void foundation | No Supabase posting/voiding RPC calls, opening-stock workflow, or concurrent/chronological behavior test. Reason validation exists in local UI/database constraints. |
| Reports | **Not implemented** | No reporting screen or data aggregation UI | Database has `stock_as_of` and some balance/sale views, but no report page or authenticated RPC rendering exists. |
| Audit history | **Partially implemented** | `audit_logs`, audit triggers, append-only actor checks, and catalog audit assertions exist | No audit-history frontend or behavioral trigger test. The migration/audit foundation passed catalog validation and clean reset, but audit writes have not been tested as authenticated transactions. |

## Database implementation assessment

### Implemented and migration-tested

- Clean local Supabase migration/start/reset.
- Required application tables and seed of the Rp35,000/kg starting default.
- UUID primary keys and historical foreign-key relationships.
- Weight, amount, status, payment-method, sale, employee, payroll, and opening-stock constraints.
- RLS enabled and FORCE RLS applied to the intended public tables.
- Dedicated NOLOGIN `dsm_function_owner`, with USAGE/CREATE on `public` and `private`.
- Catalog ownership and schema-privilege assertions.
- Fixed `search_path = ''` on SECURITY DEFINER functions.
- No SUPERUSER or `BYPASSRLS` setting on the dedicated owner.
- Audit table/triggers and append-only application write restrictions.

### Implemented but not behaviorally tested

- FIFO payment allocation and reversal calculations.
- Concurrent payment, reversal, harvest correction, and harvest void locking.
- Sale handoff chronology and stock-negative prevention.
- Inventory adjustment chronology and opening-stock origin.
- Salary effective-period split and calendar-day proration.
- Payroll correction append-only recording.
- Credit-sale approval fields and constraints.
- Default harvest-price dual approval.
- RLS read policies and direct-DML restrictions under authenticated test JWTs.
- Audit trigger actor/action classification.

### Missing or unresolved database behavior

- Credit installment settlement ledger and settlement RPCs.
- Post-payment harvest financial adjustment RPC and approval policy.
- Paid-payroll correction effect.
- Opening-stock quantity/timestamp entry.
- Bu Tuti/Pak Dedi identity provisioning.
- Unknown historical-time manager review workflow beyond separate historical records.
- Employee salary history UI and repeated effective-date policy tests.
- Additional staff role/permission matrix.

## Frontend and Supabase connection assessment

No Supabase JavaScript client or Supabase RPC calls were found in the frontend. Searches found no `createClient`, `supabase.from`, `supabase.rpc`, Supabase environment variables, or service-role key references.

The current data connection is exclusively browser `localStorage`:

- `dedy_farmers`
- `dedy_harvests`
- `dedy_stock_transactions`
- `dedy_harvest_receipts`

This is prototype behavior, not database integration. It has no shared authentication identity, row-level security context, server-authoritative timestamps, database concurrency, or durable audit trail.

## Security findings

1. **Demo authentication is a route-bypass risk.** The login form contains no real authentication and any password of four characters except `salah123` reaches the dashboard.
2. **No route/session guard exists.** Any user can open dashboard, farmer, and harvest pages directly.
3. **Prototype localStorage can be modified freely.** Browser code can change stock, harvest, receipt, and farmer data without database validation.
4. **Prototype sale confirmation is not identity proof.** A checkbox in dashboard UI is not an authenticated Bu Tuti capability.
5. **Farmer prototype deletion conflicts with approved archive behavior.** It permanently removes browser records rather than setting `is_active = false`.
6. **No trusted account provisioning exists.** Bu Tuti/Pak Dedi profile flags and capabilities are not provisioned through application code or SQL setup.
7. **Database RLS behavior is not browser-tested.** Direct-DML restrictions and capability policies need authenticated JWT behavioral tests.
8. **SECURITY DEFINER functions require end-to-end invocation tests.** Catalog ownership and fixed search paths pass static checks, but privileged mutation behavior is not yet verified.
9. **No Supabase credentials or service-role secret are present in frontend code.** This is currently safe, but credentials and client initialization will be required for integration.

## Approved business-rule coverage

| Approved rule | Database | Frontend |
|---|---|---|
| Separate Bu Tuti/Pak Dedi accounts | Profile/capability fields exist | Not implemented |
| Pak Dedi limited to payroll correction/default-price approval | Capability fields exist | Not provisioned or UI-enabled |
| Rp35,000/kg starting default | Seeded in `harvest_default_prices` | Harvest UI still has a client-side Rp35,000 default |
| Individual harvest prices | Harvest table/function support | Prototype UI supports individual price |
| Future default requires two approvals | Request/approval functions exist | No approval UI |
| Bu Tuti-only unpaid harvest correction | Capability/function exists | No UI |
| Partial FIFO farmer payments | Tables/functions exist | No UI or behavioral test |
| Bu Tuti-only payment reversals | Capability/function exists | No UI or behavioral test |
| Credit sale Bu Tuti approval | Sale fields/function exist | No full sales UI |
| Cash/bank-transfer sales | Constraints exist | Prototype sale dialog has no buyer/payment fields |
| Zero-price reason | Database constraints exist | No frontend-specific workflow |
| Monthly fixed salary/full payment | Payroll foundations exist | No payroll UI |
| Calendar-day final proration | Calculation implemented structurally | Not behaviorally tested |
| Payroll corrections by Bu Tuti/Pak Dedi | Append-only table/function exists | No UI or paid-effect approval |
| Bu Tuti salary changes | Salary-history/RPC foundation exists | No UI |
| Stock opening count at go-live | Unseeded table support | No opening workflow |
| Backdated timestamps | Business timestamp fields exist | Prototype uses browser timestamps, no production workflow |
| Unknown actual time manager review | Historical table review fields exist | No enforced UI/workflow |
| Archive instead of hard delete | Farmer/employee archive RPCs exist | Farmer UI hard deletes |
| Asia/Jakarta | WIB helpers/reporting fields exist | Frontend uses Indonesian time formatting |

## Testing evidence

### Executed

- Local Supabase `start`: passed.
- Clean local Supabase `db reset`: passed.
- `foundation_audit.sql`: passed against the reset local database.
- Node unit tests: 7/7 passed.
- `npm run lint`: passed.
- `npm run build`: passed.
- `git diff --check`: passed.

### Not executed

- Supabase Auth sign-in/logout/session restoration.
- Authenticated RLS direct-DML tests.
- Bu Tuti/Pak Dedi capability isolation.
- FIFO payment/reversal behavior.
- Reversal concurrency.
- Harvest correction concurrency.
- Sale stock chronology.
- Inventory posting/void concurrency.
- Payroll salary-effective-period behavior.
- Browser end-to-end tests.
- Mobile browser interaction tests.
- Full Supabase RPC integration tests.

## Prioritized implementation plan

### Priority 1: Supabase foundation and authentication

1. Add a Supabase JavaScript client using publishable/anon configuration only.
2. Integrate real sign-in, sign-out, session restoration, and protected-route behavior.
3. Provision Bu Tuti and Pak Dedi through a trusted database/admin process.
4. Enforce active `user_profiles` and capability checks in every relevant screen.
5. Remove demo credentials and password logic from the login page.

### Priority 2: Farmer and harvest module

1. Replace farmer `localStorage` CRUD with `create_farmer`, `update_farmer`, and `archive_farmer`.
2. Add duplicate-phone warning without database uniqueness.
3. Replace harvest `localStorage` storage with `record_harvest`.
4. Pass explicit/omitted default price correctly, with individual harvest overrides.
5. Generate receipts only after confirmed database harvest creation.
6. Store payment status only from actual payment records.

### Priority 3: Opening stock and stock ledger

1. Implement go-live physical opening-stock capture.
2. Remove prototype ledger/reconciliation use for production data.
3. Replace dashboard stock calculations with `stock_as_of` and RPC transaction reads.
4. Use database sequence/advisory-lock behavior for harvest, sale, adjustment, and void operations.
5. Add actual backdated effective-time entry and unknown-time review handling.

### Priority 4: Sales and adjustments

1. Build a complete sales screen with buyer name, buyer phone, quantity, price, and payment method.
2. Integrate Bu Tuti credit approval and confirmed physical handoff RPCs.
3. Add inventory adjustment posting and void UI with mandatory reasons.
4. Keep credit settlements disabled until formal approval of the installment workflow.

### Priority 5: Farmer payments

1. Build draft/completion/void payment screens.
2. Integrate FIFO allocation and idempotency RPC behavior.
3. Build Bu Tuti-only reversal UI with reason and funds-returned versus record-correction types.
4. Execute behavioral FIFO/reversal/concurrency tests.

### Priority 6: Employees and payroll

1. Add employee create/update/archive screens.
2. Add Bu Tuti-only salary-history management.
3. Add monthly payroll generation, due, paid, and unpaid void flows.
4. Add Bu Tuti/Pak Dedi payroll correction UI without changing paid payroll until effects are approved.
5. Execute effective-date, proration, and full-payment tests.

### Priority 7: Approvals and audit

1. Build secure approval UI for harvest default changes.
2. Integrate credit-sale approval and sale-handoff capabilities.
3. Show audit history only to authorized manager profiles.
4. Test each approval actor and audit event.

### Priority 8: Reports and behavioral validation

1. Build stock, harvest, sales, farmer balance, payroll, and audit reports.
2. Convert reports to Asia/Jakarta date boundaries.
3. Add browser E2E tests, RLS test users, and concurrent transaction tests.
4. Add backup/recovery and production configuration checks.
