const startHash = new URLSearchParams(location.hash.slice(1));
let recovering = startHash.get('type') === 'recovery';
const db = supabase.createClient(SUPABASE_URL, SUPABASE_KEY);
const $ = id => document.getElementById(id);
const say = text => { $('msg').textContent = text || ''; };
const show = id => document.querySelectorAll('section').forEach(s => s.hidden = s.id !== id);

const applyTheme = t => { document.documentElement.dataset.theme = t; };
let theme = matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light';
try { theme = localStorage.getItem('theme') || theme; } catch {}
applyTheme(theme);
$('theme').onclick = () => {
  theme = theme === 'dark' ? 'light' : 'dark';
  applyTheme(theme);
  try { localStorage.setItem('theme', theme); } catch {}
};
document.querySelectorAll('[data-go]').forEach(b => b.onclick = () => { say(); show(b.dataset.go); });

function handle(id, action) {
  $(id).onsubmit = async e => {
    e.preventDefault();
    const button = e.target.querySelector('button');
    button.disabled = true; say('Working…');
    try { await action(Object.fromEntries(new FormData(e.target)), e.target); }
    catch (err) { say(err.message); }
    button.disabled = false;
  };
}
const check = ({ data, error }) => { if (error) throw error; return data; };

async function render() {
  const { data: { session } } = await db.auth.getSession();
  if (recovering && session) return show('newpass');
  if (!session) return show('login');
  const { data: p, error } = await db.from('profiles').select('*').eq('id', session.user.id).single();
  if (error) { show('login'); return say(error.message); }
  if (p.status === 'suspended') {
    await db.auth.signOut(); show('login');
    return say('Your account is suspended. Contact the administrator.');
  }
  $('hello').textContent = 'Welcome, ' + p.full_name;
  $('details').textContent = `@${p.username}, ${p.email}${p.role === 'admin' ? ' (administrator)' : ''}`;
  $('profileForm').full_name.value = p.full_name;
  $('profileForm').username.value = p.username;
  show('account');
}

handle('loginForm', async f => {
  check(await db.auth.signInWithPassword(f)); say(); await render();
});
handle('registerForm', async (f, form) => {
  const username = f.username.toLowerCase();
  if (!check(await db.rpc('username_available', { name: username }))) throw new Error('That username is taken.');
  check(await db.auth.signUp({ email: f.email, password: f.password, options: {
    data: { full_name: f.full_name.trim(), username }, emailRedirectTo: location.origin } }));
  form.reset(); show('login'); say('Check your email and open the verification link.');
});
handle('forgotForm', async f => {
  check(await db.auth.resetPasswordForEmail(f.email, { redirectTo: location.origin }));
  say('If that address has an account, a reset link is on its way.');
});
handle('newpassForm', async (f, form) => {
  check(await db.auth.updateUser({ password: f.password }));
  recovering = false; form.reset(); await render(); say('Password updated.');
});
handle('profileForm', async f => {
  const { data: { user } } = await db.auth.getUser();
  check(await db.from('profiles').update({ full_name: f.full_name.trim(), username: f.username }).eq('id', user.id));
  await render(); say('Profile saved.');
});
$('logout').onclick = async () => { await db.auth.signOut(); say(); show('login'); };

db.auth.onAuthStateChange(event => {
  if (event === 'PASSWORD_RECOVERY') { recovering = true; setTimeout(render); }
});
render().then(() => { if (startHash.get('error_description')) say(startHash.get('error_description')); });
