/* global module */
(function (root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  if (root) root.DedyDataUtils = api;
})(typeof window !== 'undefined' ? window : globalThis, function () {
  async function fetchAll(query, pageSize) {
    const size = pageSize || 500;
    if (!Number.isInteger(size) || size < 1) {
      throw new Error('Ukuran halaman data tidak valid.');
    }

    const rows = [];
    for (let offset = 0; ; offset += size) {
      const result = await query.range(offset, offset + size - 1);
      if (result.error) throw result.error;
      const page = result.data || [];
      rows.push.apply(rows, page);
      if (page.length < size) break;
    }

    return { data: rows, error: null };
  }

  function businessDateJakarta(value) {
    const parts = new Intl.DateTimeFormat('en-CA', {
      timeZone: 'Asia/Jakarta',
      year: 'numeric',
      month: '2-digit',
      day: '2-digit'
    }).formatToParts(value instanceof Date ? value : new Date(value));
    const values = {};
    parts.forEach(function (part) {
      if (part.type !== 'literal') values[part.type] = part.value;
    });
    return values.year + '-' + values.month + '-' + values.day;
  }

  function isValidDate(value) {
    if (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(value)) {
      return false;
    }
    const date = new Date(value + 'T00:00:00Z');
    return !Number.isNaN(date.getTime()) && date.toISOString().slice(0, 10) === value;
  }

  function addDays(value, days) {
    const date = new Date(value + 'T00:00:00Z');
    date.setUTCDate(date.getUTCDate() + days);
    return date.toISOString().slice(0, 10);
  }

  function reportDateRange(period, date, month, customStart, customEnd) {
    let startDate;
    let endDate;
    if (period === 'daily') {
      if (!isValidDate(date)) throw new Error('Tanggal laporan tidak valid.');
      startDate = date;
      endDate = date;
    } else if (period === 'monthly') {
      if (!/^\d{4}-(0[1-9]|1[0-2])$/.test(month || '')) {
        throw new Error('Bulan laporan tidak valid.');
      }
      startDate = month + '-01';
      const monthEnd = new Date(startDate + 'T00:00:00Z');
      monthEnd.setUTCMonth(monthEnd.getUTCMonth() + 1, 0);
      endDate = monthEnd.toISOString().slice(0, 10);
    } else if (period === 'custom') {
      if (!isValidDate(customStart) || !isValidDate(customEnd)) {
        throw new Error('Rentang tanggal laporan tidak valid.');
      }
      startDate = customStart;
      endDate = customEnd;
      if (startDate > endDate) {
        throw new Error('Tanggal awal tidak boleh sesudah tanggal akhir.');
      }
    } else {
      throw new Error('Periode laporan tidak valid.');
    }

    return {
      startDate: startDate,
      endDate: endDate,
      startAt: startDate + 'T00:00:00+07:00',
      endExclusiveAt: addDays(endDate, 1) + 'T00:00:00+07:00'
    };
  }

  function compareStockEvents(a, b) {
    const timeA = new Date(a.effectiveAt).getTime();
    const timeB = new Date(b.effectiveAt).getTime();
    const timeDifference = timeA - timeB;
    if (timeDifference !== 0) return timeDifference;
    return Number(a.stockEventOrder || 0) - Number(b.stockEventOrder || 0);
  }

  return {
    fetchAll,
    businessDateJakarta,
    reportDateRange,
    compareStockEvents
  };
});
