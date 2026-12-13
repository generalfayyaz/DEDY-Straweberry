/* global module */
(function (root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  if (root) root.DedyPaymentObligations = api;
})(typeof window !== 'undefined' ? window : globalThis, function () {
  function statusFor(balance) {
    const payable = Number(balance.adjusted_payable_idr || 0);
    const paid = Number(balance.net_paid_idr || 0);
    const outstanding = Number(balance.outstanding_idr || 0);

    if (payable <= 0) return 'Tidak ada kewajiban';
    if (outstanding <= 0) return 'Lunas';
    if (paid > 0) return 'Dibayar Sebagian';
    return 'Belum Dibayar';
  }

  function summarizeByFarmer(balances) {
    const summaries = new Map();
    balances.forEach(function (balance) {
      let summary = summaries.get(balance.farmer_id);
      if (!summary) {
        summary = {
          farmer_id: balance.farmer_id,
          adjusted_payable_idr: 0,
          net_paid_idr: 0,
          outstanding_idr: 0
        };
        summaries.set(balance.farmer_id, summary);
      }
      summary.adjusted_payable_idr += Number(balance.adjusted_payable_idr || 0);
      summary.net_paid_idr += Number(balance.net_paid_idr || 0);
      summary.outstanding_idr += Number(balance.outstanding_idr || 0);
    });
    return Array.from(summaries.values());
  }

  function formatRupiah(amount) {
    return 'Rp' + Math.round(Number(amount) || 0).toLocaleString('id-ID');
  }

  function formatKg(amount) {
    return Number(amount || 0).toLocaleString('id-ID', {
      minimumFractionDigits: 2,
      maximumFractionDigits: 2
    }) + ' kg';
  }

  function ensurePanels() {
    const summaryGrid = document.getElementById('payment-net').closest('section');
    let metric = document.getElementById('payment-obligation-total');
    if (!metric) {
      summaryGrid.classList.remove('sm:grid-cols-3');
      summaryGrid.classList.add('sm:grid-cols-2', 'xl:grid-cols-4');
      const card = document.createElement('article');
      card.className = 'bg-white border border-[#E8E1D8] rounded-xl p-5';
      card.innerHTML =
        '<p class="text-sm text-[#737373]">Kewajiban Petani Tersisa</p>' +
        '<p id="payment-obligation-total" class="text-3xl font-bold mt-2">Rp0</p>';
      summaryGrid.appendChild(card);
      metric = card.querySelector('#payment-obligation-total');
    }

    let panels = document.getElementById('payment-obligation-panels');
    if (!panels) {
      panels = document.createElement('div');
      panels.id = 'payment-obligation-panels';
      panels.className = 'flex flex-col gap-6';
      panels.innerHTML =
        '<section class="bg-white border border-[#E8E1D8] rounded-xl overflow-hidden">' +
          '<div class="p-5 border-b border-[#E8E1D8]">' +
            '<h2 class="font-bold">Saldo Kewajiban per Petani</h2>' +
            '<p class="text-sm text-[#737373] mt-1">Panen tercatat sebagai kewajiban; pembayaran hanya dicatat setelah uang benar-benar diserahkan. Pembayaran sebagian dialokasikan FIFO.</p>' +
          '</div>' +
          '<div class="overflow-x-auto"><table class="w-full text-left">' +
            '<thead><tr class="bg-[#F6F0E7]">' +
              '<th class="p-4 text-sm">Petani</th><th class="p-4 text-sm text-right">Nilai Kewajiban</th>' +
              '<th class="p-4 text-sm text-right">Dibayar Bersih</th><th class="p-4 text-sm text-right">Sisa Saldo</th>' +
              '<th class="p-4 text-sm">Aksi</th>' +
            '</tr></thead><tbody id="farmer-obligation-rows"></tbody>' +
          '</table></div>' +
          '<p id="farmer-obligation-empty" class="p-8 text-center text-[#737373]" hidden>Belum ada kewajiban panen.</p>' +
        '</section>' +
        '<section class="bg-white border border-[#E8E1D8] rounded-xl overflow-hidden">' +
          '<h2 class="p-5 font-bold border-b border-[#E8E1D8]">Rincian Kewajiban Panen</h2>' +
          '<div class="overflow-x-auto"><table class="w-full text-left">' +
            '<thead><tr class="bg-[#F6F0E7]">' +
              '<th class="p-4 text-sm">Tanggal Panen</th><th class="p-4 text-sm">Petani</th>' +
              '<th class="p-4 text-sm text-right">Berat</th><th class="p-4 text-sm text-right">Harga/kg</th>' +
              '<th class="p-4 text-sm text-right">Nilai Kewajiban</th><th class="p-4 text-sm text-right">Dibayar Bersih</th>' +
              '<th class="p-4 text-sm text-right">Sisa</th><th class="p-4 text-sm">Status</th>' +
            '</tr></thead><tbody id="harvest-obligation-rows"></tbody>' +
          '</table></div>' +
          '<p id="harvest-obligation-empty" class="p-8 text-center text-[#737373]" hidden>Belum ada panen tercatat.</p>' +
        '</section>';
      const reversalSection = document.getElementById('reversal-drafts-section');
      reversalSection.parentNode.insertBefore(panels, reversalSection);
    }
    return { metric: metric, panels: panels };
  }

  function appendCell(row, text, className) {
    const cell = document.createElement('td');
    cell.className = className || 'p-4';
    cell.textContent = text;
    row.appendChild(cell);
    return cell;
  }

  function render(farmers, harvests, balances) {
    const elements = ensurePanels();
    const farmerMap = new Map(farmers.map(function (farmer) {
      return [farmer.id, farmer.name];
    }));
    const balanceByHarvest = new Map(balances.map(function (balance) {
      return [balance.harvest_id, balance];
    }));
    const summaries = summarizeByFarmer(balances);
    const totalOutstanding = balances.reduce(function (total, balance) {
      return total + Number(balance.outstanding_idr || 0);
    }, 0);
    elements.metric.textContent = formatRupiah(totalOutstanding);

    const farmerRows = document.getElementById('farmer-obligation-rows');
    farmerRows.textContent = '';
    document.getElementById('farmer-obligation-empty').hidden = summaries.length > 0;
    summaries.forEach(function (summary) {
      const row = document.createElement('tr');
      row.className = 'border-t border-[#E8E1D8]';
      appendCell(row, farmerMap.get(summary.farmer_id) || 'Petani tidak ditemukan');
      appendCell(row, formatRupiah(summary.adjusted_payable_idr), 'p-4 text-right');
      appendCell(row, formatRupiah(summary.net_paid_idr), 'p-4 text-right');
      appendCell(row, formatRupiah(summary.outstanding_idr), 'p-4 text-right font-semibold');
      const action = appendCell(row, '', 'p-4');
      if (summary.outstanding_idr > 0 && farmerMap.has(summary.farmer_id)) {
        const button = document.createElement('button');
        button.type = 'button';
        button.className = 'min-h-10 px-3 border rounded-lg';
        button.textContent = 'Catat Pembayaran';
        button.addEventListener('click', function () {
          document.getElementById('open-payment').click();
          document.getElementById('payment-farmer').value = summary.farmer_id;
        });
        action.appendChild(button);
      } else {
        action.textContent = '—';
      }
      farmerRows.appendChild(row);
    });

    const harvestRows = document.getElementById('harvest-obligation-rows');
    harvestRows.textContent = '';
    document.getElementById('harvest-obligation-empty').hidden = harvests.length > 0;
    harvests.forEach(function (harvest) {
      const balance = balanceByHarvest.get(harvest.id);
      if (!balance) {
        throw new Error('Kewajiban panen tidak ditemukan untuk catatan ' + harvest.id + '.');
      }
      const row = document.createElement('tr');
      row.className = 'border-t border-[#E8E1D8]';
      appendCell(row, harvest.harvest_date || '-');
      appendCell(row, farmerMap.get(harvest.farmer_id) || 'Petani tidak ditemukan');
      appendCell(row, formatKg(harvest.weight_kg), 'p-4 text-right');
      appendCell(row, formatRupiah(harvest.price_per_kg_idr), 'p-4 text-right');
      appendCell(row, formatRupiah(balance.adjusted_payable_idr), 'p-4 text-right');
      appendCell(row, formatRupiah(balance.net_paid_idr), 'p-4 text-right');
      appendCell(row, formatRupiah(balance.outstanding_idr), 'p-4 text-right font-semibold');
      appendCell(row, statusFor(balance));
      harvestRows.appendChild(row);
    });
  }

  return {
    statusFor: statusFor,
    summarizeByFarmer: summarizeByFarmer,
    formatRupiah: formatRupiah,
    render: render
  };
});
