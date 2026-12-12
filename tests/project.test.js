const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

const requiredPages = [
    "frontend/index.html",
    "frontend/pages/login/index.html",
    "frontend/pages/dashboard/index.html",
    "frontend/pages/farmers/index.html",
    "frontend/pages/harvest/index.html"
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
    assert.match(dashboard, /Konfirmasi Serah Terima Penjualan/);
    assert.match(dashboard, /Penyesuaian Stok/);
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
        farmerPhone: "0812-3456-7890",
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
    assert.equal(receiptModule.normalizeIndonesianPhone("0812-3456-7890"), "6281234567890");

    const url = receiptModule.buildWhatsAppUrl(first);
    assert.match(url, /^https:\/\/wa\.me\/6281234567890\?text=/);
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
