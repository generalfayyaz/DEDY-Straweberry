(function (root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  if (root) root.DedyStockLedger = api;
})(typeof window !== 'undefined' ? window : globalThis, function () {
  const TRANSACTION_KEY = 'dedy_stock_transactions';
  const HARVEST_KEY = 'dedy_harvests';
  const UPDATE_EVENT = 'dedy-stock-updated';

  function roundKg(value) {
    return Math.round((Number(value) + Number.EPSILON) * 100) / 100;
  }

  function formatKg(value) {
    return roundKg(value).toLocaleString('id-ID', {
      minimumFractionDigits: 2,
      maximumFractionDigits: 2
    }) + ' kg';
  }

  function formatRupiah(value) {
    return 'Rp' + Math.round(Number(value) || 0).toLocaleString('id-ID');
  }

  function toJakartaDate(value) {
    const date = value instanceof Date ? value : new Date(value || Date.now());
    if (Number.isNaN(date.getTime())) return '';
    return new Intl.DateTimeFormat('en-CA', {
      timeZone: 'Asia/Jakarta',
      year: 'numeric',
      month: '2-digit',
      day: '2-digit'
    }).format(date);
  }

  function toJakartaDateTime(value) {
    const date = value instanceof Date ? value : new Date(value || Date.now());
    if (Number.isNaN(date.getTime())) return '';
    return new Intl.DateTimeFormat('id-ID', {
      timeZone: 'Asia/Jakarta',
      day: '2-digit',
      month: 'short',
      year: 'numeric',
      hour: '2-digit',
      minute: '2-digit',
      timeZoneName: 'short'
    }).format(date);
  }

  function readJson(key, fallback) {
    if (typeof localStorage === 'undefined') return fallback;
    try {
      const value = JSON.parse(localStorage.getItem(key) || 'null');
      return value == null ? fallback : value;
    } catch (error) {
      throw new Error('Data browser tidak dapat dibaca: ' + error.message);
    }
  }

  function writeJson(key, value) {
    if (typeof localStorage === 'undefined') throw new Error('Penyimpanan browser tidak tersedia.');
    try {
      localStorage.setItem(key, JSON.stringify(value));
    } catch (error) {
      throw new Error('Data tidak dapat disimpan: ' + error.message);
    }
  }

  function notifyUpdated() {
    if (typeof window !== 'undefined') {
      window.dispatchEvent(new CustomEvent(UPDATE_EVENT));
    }
  }

  function getTransactions() {
    const transactions = readJson(TRANSACTION_KEY, []);
    return Array.isArray(transactions) ? transactions : [];
  }

  function saveTransactions(transactions) {
    writeJson(TRANSACTION_KEY, transactions);
    notifyUpdated();
  }

  function reconcileHarvests() {
    const transactions = getTransactions();
    const harvests = readJson(HARVEST_KEY, []);
    if (!Array.isArray(harvests) || harvests.length === 0) return transactions;

    let changed = false;
    harvests.forEach(function (harvest) {
      const weight = roundKg(harvest.weight);
      if (!(weight > 0)) return;

      const id = harvest.id || ('harvest-' + [
        harvest.farmer || '',
        harvest.date || '',
        weight,
        harvest.total || 0
      ].join('-'));
      if (transactions.some(function (item) { return item.id === id; })) return;

      const effectiveAt = harvest.effectiveAt || harvest.createdAt || new Date().toISOString();
      transactions.push({
        id: id,
        type: 'harvest',
        quantity: weight,
        reason: 'Hasil panen',
        confirmedBy: null,
        effectiveAt: effectiveAt,
        businessDate: harvest.businessDate || toJakartaDate(effectiveAt)
      });
      changed = true;
    });

    if (changed) writeJson(TRANSACTION_KEY, transactions);
    return transactions;
  }

  function calculateLedger(inputTransactions) {
    const transactions = (Array.isArray(inputTransactions) ? inputTransactions : [])
      .filter(function (item) {
        return item && item.quantity != null && Number(item.quantity) > 0;
      })
      .map(function (item) {
        return Object.assign({}, item, {
          quantity: roundKg(item.quantity),
          effectiveAt: item.effectiveAt || new Date(item.businessDate + 'T00:00:00+07:00').toISOString()
        });
      })
      .sort(function (a, b) {
        const timeDiff = new Date(a.effectiveAt).getTime() - new Date(b.effectiveAt).getTime();
        if (timeDiff !== 0) return timeDiff;
        return String(a.id).localeCompare(String(b.id));
      });

    let balance = 0;
    return transactions.map(function (item) {
      let delta = 0;
      if (item.type === 'harvest' || item.type === 'adjustment_in') {
        delta = item.quantity;
      } else if (item.type === 'sale' || item.type === 'adjustment_out') {
        delta = -item.quantity;
      }

      const nextBalance = roundKg(balance + delta);
      if (nextBalance < 0) {
        throw new Error('Saldo stok tidak boleh negatif.');
      }
      balance = nextBalance;
      return Object.assign({}, item, {
        delta: roundKg(delta),
        resultingBalance: balance
      });
    });
  }

  function getSnapshot() {
    const reconciled = reconcileHarvests();
    let ledger;
    try {
      ledger = calculateLedger(reconciled);
    } catch (error) {
      throw error;
    }

    const harvests = ledger.filter(function (item) { return item.type === 'harvest'; });
    const sales = ledger.filter(function (item) { return item.type === 'sale'; });
    const adjustments = ledger.filter(function (item) {
      return item.type === 'adjustment_in' || item.type === 'adjustment_out';
    });

    return {
      currentStock: ledger.length ? ledger[ledger.length - 1].resultingBalance : 0,
      totalHarvested: roundKg(harvests.reduce(function (sum, item) { return sum + item.quantity; }, 0)),
      totalSold: roundKg(sales.reduce(function (sum, item) { return sum + item.quantity; }, 0)),
      totalAdjustments: roundKg(adjustments.reduce(function (sum, item) { return sum + item.delta; }, 0)),
      ledger: ledger
    };
  }

  function recordHarvest(harvest) {
    if (!harvest || !(roundKg(harvest.quantity) > 0)) {
      throw new Error('Berat panen harus lebih dari 0,00 kg.');
    }
    const transactions = getTransactions();
    const effectiveAt = harvest.effectiveAt || new Date().toISOString();
    const item = {
      id: harvest.id || ('harvest-' + Date.now() + '-' + Math.random().toString(36).slice(2)),
      type: 'harvest',
      quantity: roundKg(harvest.quantity),
      reason: harvest.reason || 'Hasil panen',
      confirmedBy: null,
      effectiveAt: effectiveAt,
      businessDate: harvest.businessDate || toJakartaDate(effectiveAt)
    };
    saveTransactions(transactions.concat([item]));
    try {
      getSnapshot();
    } catch (error) {
      writeJson(TRANSACTION_KEY, transactions);
      throw error;
    }
  }

  function recordSale(sale) {
    if (!sale || !(roundKg(sale.quantity) > 0)) {
      throw new Error('Jumlah penjualan harus lebih dari 0,00 kg.');
    }
    if (sale.confirmedBy !== 'Bu Tuti') {
      throw new Error('Penjualan hanya dapat dicatat setelah serah terima dikonfirmasi oleh Bu Tuti.');
    }

    const effectiveAt = sale.effectiveAt || new Date().toISOString();
    const snapshot = getSnapshot();
    if (roundKg(sale.quantity) > snapshot.currentStock) {
      throw new Error('Penjualan melebihi stok tersedia.');
    }

    const item = {
      id: sale.id || ('sale-' + Date.now() + '-' + Math.random().toString(36).slice(2)),
      type: 'sale',
      quantity: roundKg(sale.quantity),
      reason: 'Serah terima penjualan',
      confirmedBy: 'Bu Tuti',
      effectiveAt: effectiveAt,
      businessDate: sale.businessDate || toJakartaDate(effectiveAt)
    };
    const transactions = getTransactions().concat([item]);
    saveTransactions(transactions);
  }

  function recordAdjustment(adjustment) {
    const quantity = roundKg(adjustment && adjustment.quantity);
    const reason = adjustment && String(adjustment.reason || '').trim();
    if (!(quantity > 0)) throw new Error('Jumlah penyesuaian harus lebih dari 0,00 kg.');
    if (!reason) throw new Error('Alasan penyesuaian stok wajib diisi.');

    const direction = adjustment.direction;
    if (direction !== 'in' && direction !== 'out') {
      throw new Error('Arah penyesuaian tidak valid.');
    }
    const snapshot = getSnapshot();
    if (direction === 'out' && quantity > snapshot.currentStock) {
      throw new Error('Penyesuaian keluar melebihi stok tersedia.');
    }

    const effectiveAt = adjustment.effectiveAt || new Date().toISOString();
    const item = {
      id: adjustment.id || ('adjustment-' + Date.now() + '-' + Math.random().toString(36).slice(2)),
      type: direction === 'in' ? 'adjustment_in' : 'adjustment_out',
      quantity: quantity,
      reason: reason,
      confirmedBy: adjustment.confirmedBy || null,
      effectiveAt: effectiveAt,
      businessDate: adjustment.businessDate || toJakartaDate(effectiveAt)
    };
    const transactions = getTransactions().concat([item]);
    saveTransactions(transactions);
  }

  return {
    TRANSACTION_KEY,
    HARVEST_KEY,
    UPDATE_EVENT,
    roundKg,
    formatKg,
    formatRupiah,
    toJakartaDate,
    toJakartaDateTime,
    getTransactions,
    reconcileHarvests,
    calculateLedger,
    getSnapshot,
    recordHarvest,
    recordSale,
    recordAdjustment
  };
});
