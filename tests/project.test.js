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
