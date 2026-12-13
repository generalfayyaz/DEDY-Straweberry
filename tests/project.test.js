const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

const requiredPages = [
    "frontend/index.html",
    "frontend/pages/login/index.html",
    "frontend/pages/dashboard/index.html",
    "frontend/pages/farmers/index.html",
    "frontend/pages/harvest/index.html",
    "frontend/pages/stock/index.html",
    "frontend/pages/sales/index.html",
    "frontend/pages/payments/index.html",
    "frontend/pages/payroll/index.html",
    "frontend/pages/reports/index.html"
];

test("All required application pages exist", () => {
    for (const page of requiredPages) {
        const fullPath = path.join(process.cwd(), page);
        assert.ok(fs.existsSync(fullPath), `Missing required page: ${page}`);
    }
});

test("All required application pages contain HTML content", () => {
    for (const page of requiredPages) {
        const content = fs.readFileSync(
            path.join(process.cwd(), page),
            "utf8"
        );

        assert.ok(content.includes("<html"), `${page} has no HTML element`);
        assert.ok(content.includes("</html>"), `${page} is incomplete`);
    }
});

test("Dashboard does not seed prototype opening stock", () => {
    const dashboard = fs.readFileSync(
        path.join(process.cwd(), "frontend/pages/dashboard/index.html"),
        "utf8"
    );
    assert.doesNotMatch(dashboard, /\b45\s*kg\b/i);
    assert.doesNotMatch(dashboard, /\bsimulatingLowStock\b/);
    assert.match(dashboard, /Mutasi Stok Terbaru/);
    assert.match(dashboard, /id="open-sale-btn" href="\.\.\/sales\/index\.html"/);
    assert.doesNotMatch(dashboard, /id="sale-form"/);
    assert.match(dashboard, /Penyesuaian Stok/);
    assert.match(dashboard, /DedyDataUtils\.compareStockEvents/);
    assert.match(dashboard, /stock_event_order/);
    assert.match(dashboard, /Tanggal &amp; Waktu/);
    assert.match(dashboard, /Jenis Transaksi/);
    assert.match(dashboard, /Perubahan Stok \(kg\)/);
    assert.match(dashboard, /Sisa Stok \(kg\)/);
    assert.match(dashboard, /Jenis Transaksi: ' \+ typeLabel/);
    assert.match(dashboard, /Tanggal & Waktu: /);
});

test("Stock ledger rejects negative balances and supports decimal kilograms", () => {
    const ledger = require("../frontend/assets/stock-ledger.js");

    const balanced = ledger.calculateLedger([
        {
            id: "harvest-1",
            type: "harvest",
            quantity: 10.25,
            effectiveAt: "2026-12-12T02:00:00.000Z"
        },
        {
            id: "adjustment-out-1",
            type: "adjustment_out",
            quantity: 1.5,
            effectiveAt: "2026-12-12T03:00:00.000Z"
        }
    ]);
    assert.equal(balanced.at(-1).resultingBalance, 8.75);
    assert.throws(
        () => ledger.calculateLedger([
            {
                id: "sale-1",
                type: "sale",
                quantity: 0.01,
                effectiveAt: "2026-12-12T02:00:00.000Z"
            }
        ]),
        /Saldo stok tidak boleh negatif/
    );
    assert.equal(ledger.formatKg(8.75), "8,75 kg");
});

test("Stock ledger requires Bu Tuti confirmation and adjustment reasons", () => {
    const ledger = require("../frontend/assets/stock-ledger.js");
    globalThis.localStorage = {
        values: new Map(),
        getItem(key) {
            return this.values.has(key) ? this.values.get(key) : null;
        },
        setItem(key, value) {
            this.values.set(key, String(value));
        }
    };

    ledger.recordHarvest({
        id: "test-harvest",
        quantity: 12.5,
        effectiveAt: "2026-12-12T02:00:00.000Z"
    });
    ledger.recordAdjustment({
        id: "test-adjustment-in",
        direction: "in",
        quantity: 1.25,
        reason: "Retur barang",
        effectiveAt: "2026-12-12T03:00:00.000Z"
    });

    assert.throws(
        () => ledger.recordSale({
            quantity: 1,
            effectiveAt: "2026-12-12T04:00:00.000Z"
        }),
        /dikonfirmasi oleh Bu Tuti/
    );
    assert.throws(
        () => ledger.recordAdjustment({
            direction: "out",
            quantity: 1,
            reason: "",
            effectiveAt: "2026-12-12T04:00:00.000Z"
        }),
        /Alasan penyesuaian stok wajib diisi/
    );

    ledger.recordSale({
        id: "test-sale",
        quantity: 2.5,
        confirmedBy: "Bu Tuti",
        effectiveAt: "2026-12-12T05:00:00.000Z"
    });
    const snapshot = ledger.getSnapshot();
    assert.equal(snapshot.currentStock, 11.25);
    assert.equal(snapshot.totalHarvested, 12.5);
    assert.equal(snapshot.totalSold, 2.5);
});

test("Harvest receipt preserves totals and generates unique Indonesian WhatsApp links", () => {
    const receiptModule = require("../frontend/assets/harvest-receipt.js");
    const ledgerModule = require("../frontend/assets/stock-ledger.js");
    globalThis.localStorage = {
        values: new Map(),
        getItem(key) {
            return this.values.has(key) ? this.values.get(key) : null;
        },
        setItem(key, value) {
            this.values.set(key, String(value));
        }
    };

    const first = receiptModule.createReceipt({
        harvestId: "harvest-one",
        effectiveAt: "2026-12-12T05:15:00.000Z",
        businessDate: "2026-12-12",
        farmerName: "Asep",
        farmerPhone: "0000000000",
        quantityKg: 10.25,
        pricePerKg: 35000,
        totalValue: 358750,
        paymentStatus: null
    });
    const second = receiptModule.createReceipt({
        harvestId: "harvest-two",
        effectiveAt: "2026-12-12T06:15:00.000Z",
        businessDate: "2026-12-12",
        farmerName: "Siti",
        farmerPhone: "",
        quantityKg: 2.5,
        pricePerKg: 34000,
        totalValue: 85000,
        paymentStatus: null
    });

    assert.match(first.receiptNumber, /^NP-\d{8}-001$/);
    assert.match(second.receiptNumber, /^NP-\d{8}-002$/);
    assert.equal(first.quantityKg, 10.25);
    assert.equal(first.pricePerKg, 35000);
    assert.equal(first.totalValue, 358750);
    assert.equal(first.paymentStatus, null);
    assert.equal(receiptModule.normalizeIndonesianPhone("0000000000"), "62000000000");

    const url = receiptModule.buildWhatsAppUrl(first);
    assert.match(url, /^https:\/\/wa\.me\/62000000000\?text=/);
    assert.match(decodeURIComponent(url), /Nota Panen/);
    assert.match(decodeURIComponent(url), /Total nilai panen: Rp358\.750/);
    assert.equal(receiptModule.buildWhatsAppUrl(second), "");

    const message = receiptModule.buildWhatsAppMessage(first);
    assert.doesNotMatch(message, /Status pembayaran/);

    const stockBefore = ledgerModule.getSnapshot().currentStock;
    receiptModule.createReceipt({
        harvestId: "receipt-only-harvest",
        effectiveAt: "2026-12-12T07:15:00.000Z",
        farmerName: "Asep",
        quantityKg: 1.25,
        pricePerKg: 35000,
        totalValue: 43750
    });
    assert.equal(ledgerModule.getSnapshot().currentStock, stockBefore);
});

test("Harvest page has receipt preview, WhatsApp, print, and stock-safe generation", () => {
    const harvestPage = fs.readFileSync(
        path.join(process.cwd(), "frontend/pages/harvest/index.html"),
        "utf8"
    );
    assert.match(harvestPage, /id="harvest-receipt-preview"/);
    assert.match(harvestPage, /Bagikan melalui WhatsApp/);
    assert.match(harvestPage, /Cetak Nota/);
    assert.match(harvestPage, /Nomor telepon petani belum tersedia/);
    assert.match(harvestPage, /DedyHarvestReceipt\.createReceipt/);

    const printIndex = harvestPage.indexOf("@media print");
    assert.ok(printIndex >= 0);
    assert.match(harvestPage.slice(printIndex), /#harvest-receipt-preview/);
});

test("Harvest requires actual time and displays the posted opening-stock reference", () => {
    const harvestPage = fs.readFileSync(
        path.join(process.cwd(), "frontend/pages/harvest/index.html"),
        "utf8"
    );
    const timeInput = harvestPage.match(/<input id="harvest-time-input"[^>]*>/);

    assert.ok(timeInput);
    assert.match(timeInput[0], /\brequired\b/);
    assert.doesNotMatch(timeInput[0], /\bvalue=/);
    assert.match(
        harvestPage,
        /Masukkan waktu panen sebenarnya\. Waktu panen tidak boleh lebih awal dari waktu stok awal\./
    );
    assert.match(harvestPage, /\.from\('inventory_adjustments'\)/);
    assert.match(harvestPage, /\.eq\('reason', 'opening_balance'\)/);
    assert.match(harvestPage, /\.eq\('status', 'posted'\)/);
    assert.match(harvestPage, /Stok awal belum diposting\./);
    assert.match(harvestPage, /if \(!harvestTimeInput\.value\)/);
    assert.match(
        harvestPage,
        /dateInput\.value = DedyDataUtils\.businessDateJakarta\(new Date\(\)\)/
    );
    assert.match(
        harvestPage,
        /const actualTime = harvestTimeInput\.value;\s+const effectiveAt = businessDate \+ 'T' \+ actualTime \+ ':00\+07:00';/
    );
    assert.match(harvestPage, /p_stock_effective_at:\s*effectiveAt/);
    assert.match(harvestPage, /harvestTimeInput\.value = ''/);
});

test("Authentication UI uses shared Supabase client and no demo password", () => {
    const login = fs.readFileSync(
        path.join(process.cwd(), "frontend/pages/login/index.html"),
        "utf8"
    );
    assert.match(login, /assets\/vendor\/supabase\.js/);
    assert.match(login, /assets\/supabase-client\.js/);
    assert.match(login, /DedySupabase\.signIn/);
    assert.doesNotMatch(login, /panen2026|salah123|demo-error-btn/);

    const packageJson = JSON.parse(fs.readFileSync(
        path.join(process.cwd(), "package.json"),
        "utf8"
    ));
    assert.ok(packageJson.dependencies["@supabase/supabase-js"]);
});

test("Protected application pages use the shared shell and require Supabase sessions", () => {
    const pages = [
        ["dashboard", "Beranda"],
        ["farmers", "Data Petani"],
        ["harvest", "Catat Panen"],
        ["stock", "Stok Stroberi"],
        ["sales", "Penjualan & Distribusi"],
        ["payments", "Pembayaran Petani"],
        ["payroll", "Penggajian Pegawai"],
        ["reports", "Laporan Usaha"]
    ];

    for (const [pageId, title] of pages) {
        const page = `frontend/pages/${pageId}/index.html`;
        const content = fs.readFileSync(path.join(process.cwd(), page), "utf8");
        assert.match(content, /assets\/vendor\/supabase\.js/);
        assert.match(content, /assets\/supabase-client\.js/);
        assert.match(content, /DedySupabase\.requireSession/);
        assert.match(content, new RegExp(`data-dsm-page="${pageId}"`));
        assert.match(content, new RegExp(`data-dsm-active-page="${pageId}"`));
        assert.match(content, new RegExp(`data-dsm-title="${title.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}"`));
        assert.match(content, /assets\/app-shell\.css/);
        assert.match(content, /assets\/app-shell\.js/);
        assert.match(content, /<main class="dsm-page-content">/);
        assert.doesNotMatch(content, /<aside\b|Navigasi cepat mobile|<dialog id="mobile-drawer"/);
    }

    const shell = fs.readFileSync(
        path.join(process.cwd(), "frontend/assets/app-shell.js"),
        "utf8"
    );
    assert.match(shell, /data-dsm-logout/);
    assert.match(shell, /aria-current/);
    assert.match(shell, /mobile-menu-btn/);
    assert.match(shell, /mobile-drawer/);
});

test("Shared application shell uses the design-system palette and layout tokens", () => {
    const css = fs.readFileSync(
        path.join(process.cwd(), "frontend/assets/app-shell.css"),
        "utf8"
    );
    for (const color of [
        "#fff9f0",
        "#ffffff",
        "#d9253f",
        "#2e7d4f",
        "#292929",
        "#737373"
    ]) {
        assert.ok(css.includes(color), `Missing design-system color ${color}`);
    }
    assert.match(css, /font-family:\s*Inter/);
    assert.match(css, /@media \(max-width: 1023px\)/);
});

test("Frontend auth client exposes no service-role credential", () => {
    const client = fs.readFileSync(
        path.join(process.cwd(), "frontend/assets/supabase-client.js"),
        "utf8"
    );
    assert.match(client, /sb_publishable_/);
    assert.doesNotMatch(client, /sb_secret_|service_role|SERVICE_ROLE/);
});

test("Missing modules include Supabase and no prototype stock fixtures", () => {
    for (const page of [
        "frontend/pages/stock/index.html",
        "frontend/pages/sales/index.html",
        "frontend/pages/payments/index.html",
        "frontend/pages/payroll/index.html",
        "frontend/pages/reports/index.html"
    ]) {
        const content = fs.readFileSync(path.join(process.cwd(), page), "utf8");
        assert.match(content, /DedySupabase/);
        assert.match(content, /DedySupabase\.requireSession/);
        assert.doesNotMatch(content, /\b45\s*kg\b|\b28\s*kg\b|\b18\s*kg\b/i);
    }
});

test("Data utilities paginate completely and use Jakarta business dates and stock event order", async () => {
    const dataUtils = require("../frontend/assets/data-utils.js");
    const values = ["one", "two", "three", "four", "five"];
    const offsets = [];
    const query = {
        async range(start, end) {
            offsets.push([start, end]);
            return { data: values.slice(start, end + 1), error: null };
        }
    };

    const result = await dataUtils.fetchAll(query, 2);
    assert.deepEqual(result.data, values);
    assert.deepEqual(offsets, [[0, 1], [2, 3], [4, 5]]);
    assert.equal(
        dataUtils.businessDateJakarta(new Date("2026-12-11T17:30:00.000Z")),
        "2026-12-12"
    );
    assert.deepEqual(
        dataUtils.reportDateRange("daily", "2026-12-14", "", "", ""),
        {
            startDate: "2026-12-14",
            endDate: "2026-12-14",
            startAt: "2026-12-14T00:00:00+07:00",
            endExclusiveAt: "2026-12-15T00:00:00+07:00"
        }
    );
    assert.deepEqual(
        dataUtils.reportDateRange("monthly", "", "2026-02", "", ""),
        {
            startDate: "2026-02-01",
            endDate: "2026-02-28",
            startAt: "2026-02-01T00:00:00+07:00",
            endExclusiveAt: "2026-03-01T00:00:00+07:00"
        }
    );
    assert.deepEqual(
        dataUtils.reportDateRange("custom", "", "", "2026-12-13", "2026-12-14"),
        {
            startDate: "2026-12-13",
            endDate: "2026-12-14",
            startAt: "2026-12-13T00:00:00+07:00",
            endExclusiveAt: "2026-12-15T00:00:00+07:00"
        }
    );
    assert.throws(
        () => dataUtils.reportDateRange("custom", "", "", "2026-12-14", "2026-12-13"),
        /Tanggal awal tidak boleh sesudah tanggal akhir/
    );
    assert.ok(dataUtils.compareStockEvents(
        { effectiveAt: "2026-12-12T02:00:00.000Z", stockEventOrder: 2 },
        { effectiveAt: "2026-12-12T02:00:00.000Z", stockEventOrder: 1 }
    ) > 0);
});

test("Report totals count completed payments, reversals, completed handoffs, and paid payroll once", () => {
    const reportUtils = require("../frontend/assets/report-utils.js");
    const dataUtils = require("../frontend/assets/data-utils.js");
    const report = reportUtils.summarize({
        harvests: [
            { status: "recorded", harvest_date: "2026-12-13", weight_kg: 12.34, price_per_kg_idr: 35000 },
            { status: "voided", harvest_date: "2026-12-13", weight_kg: 99, price_per_kg_idr: 35000 }
        ],
        sales: [
            { status: "completed", sale_date: "2026-12-13", quantity_kg: 50, price_per_kg_idr: 35000 },
            { status: "draft", sale_date: "2026-12-13", quantity_kg: 9, price_per_kg_idr: 35000 }
        ],
        payments: [
            { status: "completed", payment_date: "2026-12-13", amount_idr: 100000 },
            { status: "draft", payment_date: "2026-12-13", amount_idr: 90000 }
        ],
        reversals: [
            { status: "completed", reversal_date: "2026-12-14", reversal_kind: "funds_returned", amount_idr: 10000 },
            { status: "completed", reversal_date: "2026-12-14", reversal_kind: "record_correction", amount_idr: 5000 },
            { status: "draft", reversal_date: "2026-12-14", reversal_kind: "funds_returned", amount_idr: 8000 }
        ],
        payroll: [
            { status: "paid", paid_at: "2026-12-13T16:40:00.000Z", gross_amount_idr: 612903, deductions_idr: 0 },
            { status: "due", paid_at: null, gross_amount_idr: 700000, deductions_idr: 0 }
        ]
    }, dataUtils.businessDateJakarta);

    assert.deepEqual(report.totals, {
        harvestKg: 12.34,
        harvestValue: 431900,
        completedSales: 1,
        salesKg: 50,
        salesRevenue: 1750000,
        farmerPayments: 100000,
        fundsReturned: 10000,
        recordCorrections: 5000,
        allocationNetPayments: 85000,
        cashNetPayments: 90000,
        payrollPaid: 612903
    });
    assert.deepEqual(report.daily.map((row) => row.date), ["2026-12-14", "2026-12-13"]);
    assert.equal(report.daily[0].fundsReturned, 10000);
    assert.equal(report.daily[1].payrollPaid, 612903);
});

test("Priority defect recovery and opening-stock controls are wired to database workflows", () => {
    const stock = fs.readFileSync(
        path.join(process.cwd(), "frontend/pages/stock/index.html"),
        "utf8"
    );
    assert.match(stock, /id="open-opening"/);
    assert.match(stock, /id="adjust-qty" type="number"/);
    assert.match(stock, /id="adjust-date" type="date"/);
    assert.match(stock, /id="adjust-time" type="time"/);
    assert.match(stock, /id="adjust-reason" type="text"[^>]*required/);
    assert.match(stock, /p_reason:openingMode\?'opening_balance':'correction'/);
    assert.match(stock, /void_inventory_adjustment/);
    assert.match(stock, /stock_event_order/);

    const sales = fs.readFileSync(
        path.join(process.cwd(), "frontend/pages/sales/index.html"),
        "utf8"
    );
    assert.match(sales, /reasonInput\.required=zeroPrice/);
    assert.match(sales, /void_sale/);
    assert.match(sales, /credit_approved_by_user_id/);
    assert.match(sales, /Lanjutkan/);

    const payments = fs.readFileSync(
        path.join(process.cwd(), "frontend/pages/payments/index.html"),
        "utf8"
    );
    assert.match(payments, /complete_farmer_payment/);
    assert.match(payments, /complete_farmer_payment_reversal/);
    assert.match(payments, /reversal-drafts-section/);
    assert.match(payments, /DedyDataUtils\.fetchAll/);
});

test("Harvest picker submits a farmer UUID and survives receipt storage failure", () => {
    const harvest = fs.readFileSync(
        path.join(process.cwd(), "frontend/pages/harvest/index.html"),
        "utf8"
    );
    assert.match(harvest, /selectedFarmerId/);
    assert.match(harvest, /p_farmer_id:\s*farmer\.id/);
    assert.match(harvest, /p_submission_key:\s*submissionKey/);
    assert.doesNotMatch(harvest, /\.limit\(1\)/);
    assert.match(harvest, /Tersimpan di Supabase/);
});

test("A recorded harvest produces one derived payment obligation", () => {
    const foundation = fs.readFileSync(
        path.join(process.cwd(), "supabase/migrations/20261212000000_initial_database_foundation.sql"),
        "utf8"
    );
    const balancesStart = foundation.indexOf("create view public.harvest_balances");
    const balancesEnd = foundation.indexOf(
        "create view public.harvest_balances_with_outstanding",
        balancesStart
    );
    assert.ok(balancesStart >= 0);
    assert.ok(balancesEnd > balancesStart);
    const balancesView = foundation.slice(balancesStart, balancesEnd);
    assert.match(balancesView, /h\.id as harvest_id/);
    assert.match(balancesView, /h\.farmer_id/);
    assert.match(balancesView, /h\.weight_kg \* h\.price_per_kg_idr::numeric/);
    assert.match(balancesView, /where h\.status = 'recorded'/);
    assert.match(balancesView, /group by h\.id/);
    assert.match(balancesView, /from public\.farmer_payment_allocations fpa[\s\S]*fp\.status = 'completed'/);
    assert.match(balancesView, /from public\.farmer_payment_allocation_reversals fpar[\s\S]*fpr\.status = 'completed'/);
    assert.match(
        foundation.slice(balancesEnd),
        /greatest\(hb\.adjusted_payable_idr - hb\.net_paid_idr, 0\) as outstanding_idr/
    );
});

test("Harvest retries cannot duplicate obligations and failed harvests leave no orphan", () => {
    const foundation = fs.readFileSync(
        path.join(process.cwd(), "supabase/migrations/20261212000000_initial_database_foundation.sql"),
        "utf8"
    );
    const repairs = fs.readFileSync(
        path.join(process.cwd(), "supabase/migrations/20261213000000_priority_defect_repairs.sql"),
        "utf8"
    );
    assert.match(repairs, /create unique index if not exists harvests_submission_key_uq/);
    const start = repairs.indexOf("create function public.record_harvest(");
    const end = repairs.indexOf("\n$$;", start);
    assert.ok(start >= 0);
    assert.ok(end > start);
    const recordHarvest = repairs.slice(start, end);
    assert.match(recordHarvest, /from public\.harvests\s+where submission_key = p_submission_key/);
    assert.match(recordHarvest, /return v_existing\.id/);
    assert.match(recordHarvest, /private\.require_manager\(\)/);
    assert.match(recordHarvest, /insert into public\.harvests/);
    assert.match(recordHarvest, /perform private\.validate_stock_timeline\(\)/);
    assert.doesNotMatch(recordHarvest, /insert into public\.farmer_payments/);
    assert.doesNotMatch(recordHarvest, /exception\s+when/i);
    assert.match(foundation, /create view public\.harvest_balances/);
});

test("Farmer obligation status and summary reflect unpaid, partial, and full payments", () => {
    const obligations = require("../frontend/assets/payment-obligations.js");
    const unpaid = {
        farmer_id: "farmer-one",
        adjusted_payable_idr: 431900,
        net_paid_idr: 0,
        outstanding_idr: 431900
    };
    const partial = Object.assign({}, unpaid, {
        net_paid_idr: 200000,
        outstanding_idr: 231900
    });
    const paid = Object.assign({}, unpaid, {
        net_paid_idr: 431900,
        outstanding_idr: 0
    });

    assert.equal(obligations.statusFor(unpaid), "Belum Dibayar");
    assert.equal(obligations.statusFor(partial), "Dibayar Sebagian");
    assert.equal(obligations.statusFor(paid), "Lunas");
    assert.equal(
        obligations.statusFor({
            adjusted_payable_idr: 0,
            net_paid_idr: 0,
            outstanding_idr: 0
        }),
        "Tidak ada kewajiban"
    );
    assert.deepEqual(obligations.summarizeByFarmer([unpaid, partial]), [{
        farmer_id: "farmer-one",
        adjusted_payable_idr: 863800,
        net_paid_idr: 200000,
        outstanding_idr: 663800
    }]);
});

test("Farmer payment UI displays harvest obligations and offers payment entry", () => {
    const payments = fs.readFileSync(
        path.join(process.cwd(), "frontend/pages/payments/index.html"),
        "utf8"
    );
    const dashboard = fs.readFileSync(
        path.join(process.cwd(), "frontend/pages/dashboard/index.html"),
        "utf8"
    );
    assert.match(payments, /payment-obligations\.js/);
    assert.match(payments, /from\('harvest_balances_with_outstanding'\)/);
    assert.match(payments, /from\('harvests'\)\.select\('id,farmer_id,harvest_date,weight_kg,price_per_kg_idr'\)/);
    assert.match(payments, /Catat Pembayaran/);
    assert.match(payments, /render\(farmers\.data,harvests\.data,balances\.data\)/);
    assert.match(dashboard, /metric-kewajiban-petani/);
    assert.match(dashboard, /from\('harvest_balances_with_outstanding'\)/);
});

test("Payment RPCs preserve FIFO, zero-price, stored-price, and authorization rules", () => {
    const foundation = fs.readFileSync(
        path.join(process.cwd(), "supabase/migrations/20261212000000_initial_database_foundation.sql"),
        "utf8"
    );
    const repairs = fs.readFileSync(
        path.join(process.cwd(), "supabase/migrations/20261213000000_priority_defect_repairs.sql"),
        "utf8"
    );
    const paymentStart = foundation.indexOf(
        "create or replace function public.complete_farmer_payment(p_payment_id uuid)"
    );
    const paymentEnd = foundation.indexOf("\n$$;", paymentStart);
    const paymentRpc = foundation.slice(paymentStart, paymentEnd);
    assert.match(paymentRpc, /private\.require_manager\(\)/);
    assert.match(
        paymentRpc,
        /order by hb\.harvest_date, hb\.stock_effective_at, hb\.harvest_id/
    );
    assert.match(foundation, /unique \(payment_id, harvest_id\)/);
    assert.match(
        foundation,
        /round\(h\.weight_kg \* h\.price_per_kg_idr::numeric\)::bigint/
    );
    assert.doesNotMatch(
        foundation.slice(foundation.indexOf("create view public.harvest_balances\n"), foundation.indexOf("create view public.harvest_balances_with_outstanding")),
        /harvest_default_prices/
    );
    assert.match(repairs, /v_price = 0[\s\S]{0,100}zero-price reason is required/);

    const draftPaymentStart = foundation.indexOf(
        "create or replace function public.create_draft_farmer_payment("
    );
    const draftPaymentEnd = foundation.indexOf("\n$$;", draftPaymentStart);
    assert.match(foundation.slice(draftPaymentStart, draftPaymentEnd), /private\.require_manager\(\)/);

    const draftReversalStart = foundation.indexOf(
        "create or replace function public.create_draft_farmer_payment_reversal("
    );
    const draftReversalEnd = foundation.indexOf("\n$$;", draftReversalStart);
    const draftReversalRpc = foundation.slice(draftReversalStart, draftReversalEnd);
    assert.match(draftReversalRpc, /private\.require_capability\('authorize_farmer_payment_reversal'\)/);
    assert.match(draftReversalRpc, /is_bu_tuti = true/);

    const reversalStart = foundation.indexOf(
        "create or replace function public.complete_farmer_payment_reversal("
    );
    const reversalEnd = foundation.indexOf("\n$$;", reversalStart);
    const reversalRpc = foundation.slice(reversalStart, reversalEnd);
    assert.match(reversalRpc, /private\.require_capability\('authorize_farmer_payment_reversal'\)/);
    assert.match(reversalRpc, /is_bu_tuti = true/);
});

test("Reports filter business dates and include only completed or actually paid transactions", () => {
    const reportPage = fs.readFileSync(
        path.join(process.cwd(), "frontend/pages/reports/index.html"),
        "utf8"
    );
    assert.match(reportPage, /report-utils\.js/);
    assert.match(reportPage, /value="daily"/);
    assert.match(reportPage, /value="monthly"/);
    assert.match(reportPage, /value="custom"/);
    assert.match(reportPage, /reportDateRange/);
    assert.match(reportPage, /from\('harvests'\)[\s\S]*eq\('status','recorded'\)[\s\S]*gte\('harvest_date',range\.startDate\)[\s\S]*lte\('harvest_date',range\.endDate\)/);
    assert.match(reportPage, /from\('sales'\)[\s\S]*eq\('status','completed'\)[\s\S]*gte\('sale_date',range\.startDate\)[\s\S]*lte\('sale_date',range\.endDate\)/);
    assert.match(reportPage, /from\('farmer_payments'\)[\s\S]*eq\('status','completed'\)[\s\S]*gte\('payment_date',range\.startDate\)/);
    assert.match(reportPage, /from\('farmer_payment_reversals'\)\.select\('[^']*reversal_kind[^']*'\)\.eq\('status','completed'\)/);
    assert.match(reportPage, /from\('payroll'\)[\s\S]*eq\('status','paid'\)[\s\S]*gte\('paid_at',range\.startAt\)[\s\S]*lt\('paid_at',range\.endExclusiveAt\)/);
    assert.match(reportPage, /report-payment-returned/);
    assert.match(reportPage, /report-payment-corrections/);
    assert.match(reportPage, /report-payroll-paid/);
});
