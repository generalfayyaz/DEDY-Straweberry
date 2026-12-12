(function (root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  if (root) root.DedyHarvestReceipt = api;
})(typeof window !== 'undefined' ? window : globalThis, function () {
  const RECEIPT_KEY = 'dedy_harvest_receipts';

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

  function formatJakartaDateTime(value) {
    const date = value instanceof Date ? value : new Date(value || Date.now());
    if (Number.isNaN(date.getTime())) return '';
    return new Intl.DateTimeFormat('id-ID', {
      timeZone: 'Asia/Jakarta',
      day: '2-digit',
      month: 'long',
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
      throw new Error('Data nota tidak dapat dibaca: ' + error.message);
    }
  }

  function writeJson(key, value) {
    if (typeof localStorage === 'undefined') throw new Error('Penyimpanan browser tidak tersedia.');
    try {
      localStorage.setItem(key, JSON.stringify(value));
    } catch (error) {
      throw new Error('Data nota tidak dapat disimpan: ' + error.message);
    }
  }

  function getReceipts() {
    const receipts = readJson(RECEIPT_KEY, []);
    return Array.isArray(receipts) ? receipts : [];
  }

  function generateReceiptNumber(dateValue, receipts) {
    const date = dateValue instanceof Date ? dateValue : new Date(dateValue || Date.now());
    const parts = new Intl.DateTimeFormat('en-CA', {
      timeZone: 'Asia/Jakarta',
      year: 'numeric',
      month: '2-digit',
      day: '2-digit'
    }).formatToParts(date);
    const values = {};
    parts.forEach(function (part) {
      if (part.type !== 'literal') values[part.type] = part.value;
    });
    const prefix = 'NP-' + values.year + values.month + values.day + '-';
    let sequence = 1;
    const used = new Set((receipts || []).map(function (receipt) {
      return String(receipt.receiptNumber || '');
    }));
    while (used.has(prefix + String(sequence).padStart(3, '0'))) sequence += 1;
    return prefix + String(sequence).padStart(3, '0');
  }

  function normalizeIndonesianPhone(phone) {
    let digits = String(phone || '').replace(/\D/g, '');
    if (!digits) return '';
    if (digits.startsWith('0')) digits = '62' + digits.slice(1);
    if (!digits.startsWith('62')) digits = '62' + digits;
    return digits;
  }

  function buildWhatsAppMessage(receipt) {
    const lines = [
      'Nota Panen - Dedy Strobery',
      'Nomor: ' + receipt.receiptNumber,
      'Tanggal: ' + formatJakartaDateTime(receipt.effectiveAt),
      'Petani: ' + receipt.farmerName,
      'Jumlah: ' + formatKg(receipt.quantityKg),
      'Harga per kg: ' + formatRupiah(receipt.pricePerKg),
      'Total nilai panen: ' + formatRupiah(receipt.totalValue),
      '',
      '*Data prototipe lokal. Belum terhubung ke sistem produksi.*'
    ];
    if (receipt.paymentStatus) {
      lines.splice(7, 0, 'Status pembayaran: ' + receipt.paymentStatus);
    }
    return lines.join('\n');
  }

  function buildWhatsAppUrl(receipt) {
    const phone = normalizeIndonesianPhone(receipt.farmerPhone);
    if (!phone) return '';
    return 'https://wa.me/' + phone + '?text=' + encodeURIComponent(buildWhatsAppMessage(receipt));
  }

  function createReceipt(harvest) {
    if (!harvest || !(roundKg(harvest.quantityKg) > 0)) {
      throw new Error('Jumlah panen tidak valid.');
    }
    if (!String(harvest.farmerName || '').trim()) {
      throw new Error('Nama petani tidak tersedia.');
    }

    const effectiveAt = harvest.effectiveAt || new Date().toISOString();
    const receipts = getReceipts();
    const receipt = {
      receiptNumber: generateReceiptNumber(effectiveAt, receipts),
      harvestId: harvest.harvestId || null,
      effectiveAt: effectiveAt,
      businessDate: harvest.businessDate || '',
      farmerName: String(harvest.farmerName).trim(),
      farmerPhone: String(harvest.farmerPhone || '').trim(),
      quantityKg: roundKg(harvest.quantityKg),
      pricePerKg: Math.round(Number(harvest.pricePerKg) || 0),
      totalValue: Object.prototype.hasOwnProperty.call(harvest, 'totalValue')
        ? Math.round(Number(harvest.totalValue) || 0)
        : Math.round(roundKg(harvest.quantityKg) * (Number(harvest.pricePerKg) || 0)),
      paymentStatus: harvest.paymentStatus || null,
      createdAt: new Date().toISOString(),
      prototype: true
    };
    writeJson(RECEIPT_KEY, [receipt].concat(receipts));
    return receipt;
  }

  function findFarmerPhone(farmers, farmerName) {
    if (!Array.isArray(farmers)) return '';
    const farmer = farmers.find(function (item) {
      return item && typeof item === 'object'
        && String(item.name || '').trim().toLowerCase() === String(farmerName || '').trim().toLowerCase();
    });
    return farmer ? String(farmer.phone || '').trim() : '';
  }

  return {
    RECEIPT_KEY,
    roundKg,
    formatKg,
    formatRupiah,
    formatJakartaDateTime,
    getReceipts,
    generateReceiptNumber,
    normalizeIndonesianPhone,
    buildWhatsAppMessage,
    buildWhatsAppUrl,
    createReceipt,
    findFarmerPhone
  };
});
