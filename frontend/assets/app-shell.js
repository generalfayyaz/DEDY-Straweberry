(function (root) {
  const pages = [
    { id: 'dashboard', title: 'Beranda', label: 'Beranda', icon: 'home' },
    { id: 'farmers', title: 'Data Petani', label: 'Petani', icon: 'group' },
    { id: 'harvest', title: 'Catat Panen', label: 'Panen', icon: 'agriculture' },
    { id: 'stock', title: 'Stok Stroberi', label: 'Stok', icon: 'inventory_2' },
    { id: 'sales', title: 'Penjualan & Distribusi', label: 'Penjualan', icon: 'storefront' },
    { id: 'payments', title: 'Pembayaran Petani', label: 'Pembayaran Petani', icon: 'payments' },
    { id: 'payroll', title: 'Penggajian Pegawai', label: 'Gaji', icon: 'payments' },
    { id: 'reports', title: 'Laporan Usaha', label: 'Laporan', icon: 'bar_chart' }
  ];

  function moduleUrl(name) {
    const path = root.location.pathname;
    if (/\/pages\/[^/]+\/index\.html$/i.test(path)) {
      return '../' + name + '/index.html';
    }
    return 'pages/' + name + '/index.html';
  }

  function createElement(tag, className, text) {
    const element = document.createElement(tag);
    if (className) element.className = className;
    if (text) element.textContent = text;
    return element;
  }

  function createLink(page, activePage, mobile) {
    const link = createElement('a', 'dsm-nav-link', page.label);
    link.href = moduleUrl(page.id);
    link.dataset.dsmPageLink = page.id;
    if (page.id === activePage) link.setAttribute('aria-current', 'page');

    const icon = createElement('span', 'material-symbols-outlined', page.icon);
    icon.setAttribute('aria-hidden', 'true');
    link.prepend(icon);
    if (mobile) link.addEventListener('click', function () {
      const drawer = document.getElementById('mobile-drawer');
      if (drawer && drawer.open) drawer.close();
    });
    return link;
  }

  function createNavigation(activePage, mobile) {
    const nav = createElement('nav', 'dsm-navigation');
    nav.setAttribute('aria-label', mobile ? 'Navigasi mobile' : 'Navigasi utama');
    pages.forEach(function (page) {
      nav.appendChild(createLink(page, activePage, mobile));
    });
    return nav;
  }

  function createLogoutLink() {
    const link = createElement('a', 'dsm-logout', 'Keluar');
    link.href = moduleUrl('login');
    link.setAttribute('data-dsm-logout', '');
    const icon = createElement('span', 'material-symbols-outlined', 'logout');
    icon.setAttribute('aria-hidden', 'true');
    link.prepend(icon);
    return link;
  }

  function createBrand() {
    const brand = createElement('div', 'dsm-brand');
    const mark = createElement('span', 'dsm-brand-mark', 'DS');
    mark.setAttribute('aria-hidden', 'true');
    const text = createElement('span', 'dsm-brand-name', 'Dedy Strobery Manager');
    brand.append(mark, text);
    return brand;
  }

  function createSidebar(activePage) {
    const sidebar = createElement('aside', 'dsm-sidebar');
    sidebar.appendChild(createBrand());
    sidebar.appendChild(createNavigation(activePage, false));
    const footer = createElement('div', 'dsm-sidebar-footer');
    footer.appendChild(createLogoutLink());
    sidebar.appendChild(footer);
    return sidebar;
  }

  function createDrawer(activePage) {
    const drawer = createElement('dialog', 'dsm-drawer');
    drawer.id = 'mobile-drawer';
    drawer.setAttribute('aria-labelledby', 'mobile-drawer-title');
    const header = createElement('div', 'dsm-drawer-header');
    const title = createElement('h2', '', 'Navigasi');
    title.id = 'mobile-drawer-title';
    const close = createElement('button', 'dsm-drawer-close', 'Tutup');
    close.id = 'close-drawer-btn';
    close.type = 'button';
    close.setAttribute('aria-label', 'Tutup menu');
    close.addEventListener('click', function () { drawer.close(); });
    header.append(title, close);
    drawer.append(header, createNavigation(activePage, true));
    const footer = createElement('div', 'dsm-drawer-footer');
    footer.appendChild(createLogoutLink());
    drawer.appendChild(footer);
    drawer.addEventListener('click', function (event) {
      if (event.target === drawer) drawer.close();
    });
    return drawer;
  }

  function createHeader(title) {
    const header = createElement('header', 'dsm-global-header');
    const left = createElement('div', 'dsm-header-left');
    const menuButton = createElement('button', 'dsm-menu-button');
    menuButton.id = 'mobile-menu-btn';
    menuButton.type = 'button';
    menuButton.setAttribute('aria-label', 'Buka menu navigasi');
    menuButton.setAttribute('aria-controls', 'mobile-drawer');
    menuButton.setAttribute('aria-haspopup', 'dialog');
    const menuIcon = createElement('span', 'material-symbols-outlined', 'menu');
    menuIcon.setAttribute('aria-hidden', 'true');
    menuButton.appendChild(menuIcon);
    menuButton.addEventListener('click', function () {
      const drawer = document.getElementById('mobile-drawer');
      if (drawer && !drawer.open) drawer.showModal();
    });

    const heading = createElement('h1', 'dsm-header-title', title);
    left.append(menuButton, heading);
    const profile = createElement('div', 'dsm-user-profile');
    const name = createElement('span', 'dsm-user-name');
    name.setAttribute('data-dsm-user-name', '');
    name.textContent = 'Memuat akun';
    const initials = createElement('span', 'dsm-user-initials');
    initials.setAttribute('data-dsm-user-initials', '');
    initials.textContent = '--';
    initials.setAttribute('aria-hidden', 'true');
    profile.append(name, initials);
    header.append(left, profile);
    return header;
  }

  function removeDuplicatePageHeading(main, title) {
    const heading = Array.from(main.querySelectorAll('h1, h2')).find(function (item) {
      return item.textContent.trim() === title;
    });
    if (heading) heading.remove();
  }

  function renderApplicationShell() {
    const body = document.body;
    if (!body || body.dataset.dsmShellMounted === 'true') return;

    const pageId = body.dataset.dsmPage;
    const page = pages.find(function (item) { return item.id === pageId; });
    const main = document.querySelector('main');
    if (!page || !main) {
      throw new Error('Application shell requires a valid page id and a main content element.');
    }

    const activePage = body.dataset.dsmActivePage || page.id;
    const title = body.dataset.dsmTitle || page.title;
    const root = main;
    let layoutRoot = root;
    while (layoutRoot.parentElement && layoutRoot.parentElement !== body) {
      layoutRoot = layoutRoot.parentElement;
    }

    removeDuplicatePageHeading(main, title);
    main.className = 'dsm-page-content';
    main.removeAttribute('style');

    const layout = createElement('div', 'dsm-app-layout');
    const workspace = createElement('div', 'dsm-workspace');
    layout.append(createSidebar(activePage), workspace, createDrawer(activePage));
    body.insertBefore(layout, layoutRoot);
    workspace.append(createHeader(title), main);
    if (layoutRoot !== main) layoutRoot.remove();

    body.querySelectorAll('nav[aria-label="Navigasi cepat mobile"]').forEach(function (nav) {
      nav.remove();
    });
    body.querySelectorAll('#mobile-drawer').forEach(function (drawer) {
      if (drawer !== layout.querySelector('#mobile-drawer')) drawer.remove();
    });

    body.dataset.dsmShellMounted = 'true';
    if (root.DedySupabase) root.DedySupabase.installLogoutHandlers();
  }

  function formatKg(value) {
    return (Number(value) || 0).toLocaleString('id-ID', {
      minimumFractionDigits: 2,
      maximumFractionDigits: 2
    }) + ' kg';
  }

  function formatRupiah(value) {
    return 'Rp' + Math.round(Number(value) || 0).toLocaleString('id-ID');
  }

  async function protectPage() {
    if (!root.DedySupabase) return null;
    const loginUrl = moduleUrl('login');
    return root.DedySupabase.requireSession(loginUrl);
  }

  root.DedyAppShell = {
    moduleUrl,
    formatKg,
    formatRupiah,
    protectPage,
    renderApplicationShell
  };
  renderApplicationShell();
})(typeof window !== 'undefined' ? window : globalThis);
