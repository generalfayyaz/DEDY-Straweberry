/* global module */
(function (root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  if (root) root.DedyReportUtils = api;
})(typeof window !== 'undefined' ? window : globalThis, function () {
  function summarize(data, businessDateJakarta) {
    const totals = {
      harvestKg: 0,
      harvestValue: 0,
      completedSales: 0,
      salesKg: 0,
      salesRevenue: 0,
      farmerPayments: 0,
      fundsReturned: 0,
      recordCorrections: 0,
      allocationNetPayments: 0,
      cashNetPayments: 0,
      payrollPaid: 0
    };
    const daily = new Map();

    function day(date) {
      let row = daily.get(date);
      if (!row) {
        row = {
          date: date,
          harvestKg: 0,
          harvestValue: 0,
          completedSales: 0,
          salesKg: 0,
          salesRevenue: 0,
          farmerPayments: 0,
          fundsReturned: 0,
          recordCorrections: 0,
          payrollPaid: 0
        };
        daily.set(date, row);
      }
      return row;
    }

    (data.harvests || []).forEach(function (harvest) {
      if (harvest.status !== 'recorded') return;
      const weight = Number(harvest.weight_kg || 0);
      const value = Math.round(weight * Number(harvest.price_per_kg_idr || 0));
      totals.harvestKg += weight;
      totals.harvestValue += value;
      day(harvest.harvest_date).harvestKg += weight;
      day(harvest.harvest_date).harvestValue += value;
    });

    (data.sales || []).forEach(function (sale) {
      if (sale.status !== 'completed') return;
      const quantity = Number(sale.quantity_kg || 0);
      const value = Math.round(quantity * Number(sale.price_per_kg_idr || 0));
      totals.completedSales += 1;
      totals.salesKg += quantity;
      totals.salesRevenue += value;
      const row = day(sale.sale_date);
      row.completedSales += 1;
      row.salesKg += quantity;
      row.salesRevenue += value;
    });

    (data.payments || []).forEach(function (payment) {
      if (payment.status !== 'completed') return;
      const amount = Number(payment.amount_idr || 0);
      totals.farmerPayments += amount;
      day(payment.payment_date).farmerPayments += amount;
    });

    (data.reversals || []).forEach(function (reversal) {
      if (reversal.status !== 'completed') return;
      const amount = Number(reversal.amount_idr || 0);
      const row = day(reversal.reversal_date);
      if (reversal.reversal_kind === 'funds_returned') {
        totals.fundsReturned += amount;
        row.fundsReturned += amount;
      } else if (reversal.reversal_kind === 'record_correction') {
        totals.recordCorrections += amount;
        row.recordCorrections += amount;
      }
    });

    (data.payroll || []).forEach(function (payroll) {
      if (payroll.status !== 'paid') return;
      const amount = Number(payroll.gross_amount_idr || 0)
        - Number(payroll.deductions_idr || 0);
      const paidDate = businessDateJakarta(payroll.paid_at);
      totals.payrollPaid += amount;
      day(paidDate).payrollPaid += amount;
    });

    totals.cashNetPayments = totals.farmerPayments - totals.fundsReturned;
    totals.allocationNetPayments = totals.cashNetPayments - totals.recordCorrections;

    return {
      totals: totals,
      daily: Array.from(daily.values()).sort(function (a, b) {
        return b.date.localeCompare(a.date);
      })
    };
  }

  return { summarize: summarize };
});
