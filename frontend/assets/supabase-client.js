(function (root, factory) {
  const api = factory(root);
  root.DedySupabase = api;
})(typeof window !== 'undefined' ? window : globalThis, function (root) {
  const IS_LOCAL =
  root.location &&
  ['localhost', '127.0.0.1'].includes(root.location.hostname);

const SUPABASE_URL = IS_LOCAL
  ? 'http://127.0.0.1:54321'
  : 'https://ensmxldvykpydbkocwcv.supabase.co';

const SUPABASE_PUBLISHABLE_KEY = IS_LOCAL
  ? 'sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH'
  : 'sb_publishable_TMCGJugqkfbtzWDihrNk4g_eZBPJNTN';

  if (typeof document !== 'undefined') {
    document.documentElement.setAttribute('data-dsm-auth-loading', 'true');
    const style = document.createElement('style');
    style.textContent =
      'html[data-dsm-auth-loading="true"] body { visibility: hidden !important; }';
    document.head.appendChild(style);
  }

  if (!root.supabase || typeof root.supabase.createClient !== 'function') {
    throw new Error('Official Supabase browser client is not loaded.');
  }

  const client = root.supabase.createClient(
    SUPABASE_URL,
    SUPABASE_PUBLISHABLE_KEY,
    {
      auth: {
        persistSession: true,
        autoRefreshToken: true,
        detectSessionInUrl: true
      }
    }
  );

  let authReady = false;

  function clearAuthLoading() {
    if (typeof document !== 'undefined') {
      document.documentElement.removeAttribute('data-dsm-auth-loading');
    }
  }

  async function getSession() {
    const result = await client.auth.getSession();
    if (result.error) throw result.error;
    return result.data.session;
  }

  async function getProfile(session) {
    const activeSession = session || await getSession();
    if (!activeSession) return null;

    const result = await client
      .from('user_profiles')
      .select('user_id,display_name,role,is_active,is_bu_tuti,is_pak_dedi')
      .eq('user_id', activeSession.user.id)
      .maybeSingle();

    if (result.error) throw result.error;
    if (!result.data || result.data.is_active !== true) return null;
    return result.data;
  }

  async function requireSession(loginUrl) {
    try {
      const session = await getSession();
      if (!session) {
        clearAuthLoading();
        root.location.href = loginUrl;
        return null;
      }

      const profile = await getProfile(session);
      if (!profile) {
        await client.auth.signOut();
        clearAuthLoading();
        root.location.href = loginUrl + '?error=profile';
        return null;
      }

      authReady = true;
      updateUserLabels(profile);
      clearAuthLoading();
      installLogoutHandlers();
      return { session, profile };
    } catch {
      clearAuthLoading();
      root.location.href = loginUrl + '?error=auth';
      return null;
    }
  }

  function updateUserLabels(profile) {
    if (typeof document === 'undefined') return;
    const displayName = profile.display_name || profile.role || 'Pengguna';
    const initials = displayName
      .split(/\s+/)
      .filter(Boolean)
      .slice(0, 2)
      .map(function (part) { return part.charAt(0).toUpperCase(); })
      .join('');

    document.querySelectorAll('[data-dsm-user-name]').forEach(function (element) {
      element.textContent = displayName;
    });
    document.querySelectorAll('[data-dsm-user-initials]').forEach(function (element) {
      element.textContent = initials;
    });
  }

  async function signIn(email, password) {
    const result = await client.auth.signInWithPassword({
      email: email,
      password: password
    });
    if (result.error) throw result.error;

    const profile = await getProfile(result.data.session);
    if (!profile) {
      await client.auth.signOut();
      const error = new Error('Akun belum memiliki profil aplikasi aktif.');
      error.code = 'PROFILE_NOT_PROVISIONED';
      throw error;
    }
    return { session: result.data.session, profile };
  }

  async function signOut() {
    const result = await client.auth.signOut();
    if (result.error) throw result.error;
  }

  function installLogoutHandlers() {
    if (typeof document === 'undefined') return;
    document.querySelectorAll('[data-dsm-logout]').forEach(function (element) {
      if (element.dataset.dsmLogoutBound === 'true') return;
      element.dataset.dsmLogoutBound = 'true';
      element.addEventListener('click', async function (event) {
        event.preventDefault();
        try {
          await signOut();
        } finally {
          root.location.href = element.getAttribute('href') || '../login/index.html';
        }
      });
    });
  }

  async function initLoginPage(loginUrl, dashboardUrl) {
    try {
      const session = await getSession();
      if (session) {
        const profile = await getProfile(session);
        if (profile) {
          root.location.href = dashboardUrl;
          return;
        }
        await client.auth.signOut();
      }
    } finally {
      clearAuthLoading();
    }
  }

  client.auth.onAuthStateChange(function (event) {
    if (event === 'SIGNED_OUT' && typeof root.location !== 'undefined') {
      const path = root.location.pathname.toLowerCase();
      if (!path.endsWith('/login/index.html') && !path.endsWith('/login/')) {
        root.location.href = '../login/index.html';
      }
    }
  });

  return {
    client,
    authReady,
    getSession,
    getProfile,
    requireSession,
    signIn,
    signOut,
    initLoginPage,
    installLogoutHandlers
  };
});
