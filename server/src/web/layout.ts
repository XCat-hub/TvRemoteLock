export function escapeHtml(s: string): string {
  return s
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

export interface LayoutOptions {
  title: string;
  description?: string;
  supportEmail: string;
  signedInEmail?: string | null;
  activeNav?: 'home' | 'privacy' | 'terms' | 'login' | 'subscribe';
  body: string;
}

const CSS = `
:root {
  --bg: #f8fafc;
  --surface: #ffffff;
  --surface-alt: #f1f5f9;
  --text: #0f172a;
  --muted: #475569;
  --border: #e2e8f0;
  --primary: #2563eb;
  --primary-hover: #1d4ed8;
  --primary-soft: #eff6ff;
  --success: #15803d;
  --success-bg: #dcfce7;
  --warn: #b45309;
  --warn-bg: #fef3c7;
  --danger: #b91c1c;
  --danger-bg: #fee2e2;
  --radius: 12px;
  --shadow: 0 1px 3px rgba(15, 23, 42, 0.08), 0 1px 2px rgba(15, 23, 42, 0.04);
}
* { box-sizing: border-box; }
html { scroll-behavior: smooth; }
body {
  margin: 0;
  font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, "Helvetica Neue", Arial, sans-serif;
  color: var(--text);
  background: var(--bg);
  line-height: 1.6;
  -webkit-font-smoothing: antialiased;
}
a { color: var(--primary); text-decoration: none; }
a:hover { text-decoration: underline; }
.container { max-width: 1040px; margin: 0 auto; padding: 0 1.25rem; }
.narrow { max-width: 720px; margin: 0 auto; }
header.site-header {
  background: var(--surface);
  border-bottom: 1px solid var(--border);
  position: sticky;
  top: 0;
  z-index: 20;
}
.header-inner {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 1rem;
  min-height: 64px;
  flex-wrap: wrap;
  padding: 0.5rem 0;
}
.brand {
  display: inline-flex;
  align-items: center;
  gap: 0.6rem;
  font-weight: 700;
  font-size: 1.1rem;
  color: var(--text);
  text-decoration: none;
}
.brand:hover { text-decoration: none; }
.brand-mark {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  width: 32px;
  height: 32px;
  border-radius: 8px;
  background: var(--primary);
  color: #fff;
  font-weight: 800;
  font-size: 0.9rem;
  letter-spacing: -0.02em;
}
nav.site-nav {
  display: flex;
  align-items: center;
  gap: 1.15rem;
  flex-wrap: wrap;
  font-size: 0.95rem;
}
nav.site-nav a { color: var(--muted); font-weight: 500; }
nav.site-nav a:hover, nav.site-nav a.active { color: var(--text); text-decoration: none; }
main { padding: 2.5rem 0 4rem; }
.hero {
  background: linear-gradient(135deg, #0f172a 0%, #1e3a8a 100%);
  color: #fff;
  border-radius: 16px;
  padding: 3rem 2.25rem;
  margin-bottom: 3rem;
}
.hero h1 {
  margin: 0 0 1rem;
  font-size: clamp(1.85rem, 3.8vw, 2.75rem);
  line-height: 1.15;
  letter-spacing: -0.02em;
}
.hero p.lead {
  margin: 0 0 1.75rem;
  max-width: 640px;
  font-size: 1.1rem;
  color: #cbd5e1;
}
.hero-badges {
  display: flex;
  flex-wrap: wrap;
  gap: 0.6rem;
  margin-bottom: 1.25rem;
}
.pill {
  display: inline-block;
  padding: 0.25rem 0.7rem;
  border-radius: 999px;
  font-size: 0.8rem;
  font-weight: 600;
  background: rgba(255, 255, 255, 0.14);
  color: #e2e8f0;
}
.actions { display: flex; flex-wrap: wrap; gap: 0.75rem; align-items: center; }
.btn {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  gap: 0.4rem;
  padding: 0.68rem 1.25rem;
  border-radius: 8px;
  font-weight: 600;
  font-size: 0.95rem;
  border: 1px solid transparent;
  cursor: pointer;
  text-decoration: none;
  transition: background-color 0.15s ease, border-color 0.15s ease;
}
.btn:hover { text-decoration: none; }
.btn-primary { background: var(--primary); color: #fff; }
.btn-primary:hover { background: var(--primary-hover); }
.btn-secondary { background: var(--surface); color: var(--text); border-color: var(--border); }
.btn-secondary:hover { background: var(--surface-alt); }
.btn-hero-ghost { background: rgba(255,255,255,0.12); color: #fff; border-color: rgba(255,255,255,0.28); }
.btn-hero-ghost:hover { background: rgba(255,255,255,0.2); }
.btn-sm { padding: 0.45rem 0.9rem; font-size: 0.875rem; }
.btn-block { width: 100%; }
section.section { margin-bottom: 3.25rem; }
section.section h2 {
  margin: 0 0 0.5rem;
  font-size: 1.65rem;
  letter-spacing: -0.015em;
}
.section-sub { margin: 0 0 1.5rem; color: var(--muted); }
.grid { display: grid; gap: 1.25rem; }
.grid-3 { grid-template-columns: repeat(auto-fit, minmax(250px, 1fr)); }
.grid-2 { grid-template-columns: repeat(auto-fit, minmax(290px, 1fr)); }
.card {
  background: var(--surface);
  border: 1px solid var(--border);
  border-radius: var(--radius);
  padding: 1.5rem;
  box-shadow: var(--shadow);
}
.card.featured {
  border-color: var(--primary);
  box-shadow: 0 4px 14px rgba(37, 99, 235, 0.12);
}
.card h3 { margin: 0 0 0.5rem; font-size: 1.15rem; }
.card p { margin: 0 0 0.75rem; color: var(--muted); }
.card p:last-child { margin-bottom: 0; }
.price {
  font-size: 2rem;
  font-weight: 800;
  letter-spacing: -0.02em;
  color: var(--text);
  margin: 0.5rem 0;
}
.price span.interval { font-size: 0.95rem; font-weight: 500; color: var(--muted); }
.badge {
  display: inline-block;
  padding: 0.2rem 0.65rem;
  border-radius: 999px;
  font-size: 0.78rem;
  font-weight: 600;
}
.badge-primary { background: var(--primary-soft); color: var(--primary); }
.badge-success { background: var(--success-bg); color: var(--success); }
.badge-warn { background: var(--warn-bg); color: var(--warn); }
.badge-muted { background: var(--surface-alt); color: var(--muted); }
ul.check-list {
  list-style: none;
  padding: 0;
  margin: 1rem 0 1.25rem;
}
ul.check-list li {
  padding-left: 1.35rem;
  position: relative;
  margin-bottom: 0.45rem;
  color: var(--muted);
  font-size: 0.94rem;
}
ul.check-list li::before {
  content: "✓";
  position: absolute;
  left: 0;
  color: var(--primary);
  font-weight: 700;
}
pre.code {
  background: #0f172a;
  color: #e2e8f0;
  padding: 0.9rem 1rem;
  border-radius: 8px;
  overflow-x: auto;
  font-size: 0.85rem;
  line-height: 1.5;
  margin: 0.75rem 0;
}
code.inline {
  background: var(--surface-alt);
  padding: 0.12rem 0.35rem;
  border-radius: 4px;
  font-size: 0.88em;
}
.steps {
  display: grid;
  gap: 1rem;
  counter-reset: step;
}
.step-card {
  background: var(--surface);
  border: 1px solid var(--border);
  border-radius: var(--radius);
  padding: 1.25rem 1.5rem;
}
.step-card h3 { margin: 0 0 0.4rem; font-size: 1.05rem; }
.alert {
  padding: 0.9rem 1rem;
  border-radius: 8px;
  margin-bottom: 1.25rem;
  font-size: 0.94rem;
  border: 1px solid transparent;
}
.alert-error { background: var(--danger-bg); color: var(--danger); border-color: #fecaca; }
.alert-info { background: var(--primary-soft); color: #1e40af; border-color: #bfdbfe; }
.alert-warn { background: var(--warn-bg); color: var(--warn); border-color: #fde68a; }
.alert-success { background: var(--success-bg); color: var(--success); border-color: #bbf7d0; }
.form-group { margin-bottom: 1rem; }
.form-group label {
  display: block;
  font-size: 0.9rem;
  font-weight: 600;
  margin-bottom: 0.35rem;
}
.form-group input {
  width: 100%;
  padding: 0.65rem 0.8rem;
  border: 1px solid #cbd5e1;
  border-radius: 8px;
  font-size: 1rem;
  background: #fff;
  color: var(--text);
}
.form-group input:focus {
  outline: 2px solid rgba(37, 99, 235, 0.25);
  border-color: var(--primary);
}
.prose {
  background: var(--surface);
  border: 1px solid var(--border);
  border-radius: var(--radius);
  padding: 2rem;
  box-shadow: var(--shadow);
}
.prose h1 { margin-top: 0; font-size: 1.85rem; }
.prose h2 { margin-top: 1.75rem; font-size: 1.2rem; }
.prose p, .prose li { color: #334155; }
.prose ul { padding-left: 1.35rem; }
.meta-row {
  display: flex;
  flex-wrap: wrap;
  justify-content: space-between;
  align-items: center;
  gap: 1rem;
}
footer.site-footer {
  border-top: 1px solid var(--border);
  background: var(--surface);
  padding: 2rem 0;
  color: var(--muted);
  font-size: 0.9rem;
}
.footer-inner {
  display: flex;
  flex-wrap: wrap;
  justify-content: space-between;
  align-items: center;
  gap: 1rem;
}
.footer-links { display: flex; flex-wrap: wrap; gap: 1.25rem; }
.footer-links a { color: var(--muted); }
@media (max-width: 640px) {
  .hero { padding: 2rem 1.25rem; }
  .prose { padding: 1.35rem; }
}
`;

export function layout(opts: LayoutOptions): string {
  const active = opts.activeNav;
  const navClass = (name: LayoutOptions['activeNav']) => (active === name ? ' class="active"' : '');
  const accountLink = opts.signedInEmail
    ? `<a href="/subscribe" class="btn btn-primary btn-sm">Subscription</a>`
    : `<a href="/login" class="btn btn-primary btn-sm">Sign In</a>`;

  return `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${escapeHtml(opts.title)}</title>
${opts.description ? `<meta name="description" content="${escapeHtml(opts.description)}">` : ''}
<style>${CSS}</style>
</head>
<body>
<header class="site-header">
  <div class="container header-inner">
    <a href="/" class="brand">
      <span class="brand-mark">TV</span>
      <span>TvRemoteLock</span>
    </a>
    <nav class="site-nav" aria-label="Main navigation">
      <a href="/#features"${navClass('home')}>Features</a>
      <a href="/#pricing">Pricing</a>
      <a href="/#download">Download</a>
      <a href="/#setup">Setup</a>
      <a href="/privacy"${navClass('privacy')}>Privacy</a>
      <a href="/terms"${navClass('terms')}>Terms</a>
      ${accountLink}
    </nav>
  </div>
</header>
<main>
  <div class="container">
${opts.body}
  </div>
</main>
<footer class="site-footer">
  <div class="container footer-inner">
    <div>
      <strong>TvRemoteLock</strong> · Support: <a href="mailto:${escapeHtml(opts.supportEmail)}">${escapeHtml(opts.supportEmail)}</a>
    </div>
    <div class="footer-links">
      <a href="/">Home</a>
      <a href="/privacy">Privacy Policy</a>
      <a href="/terms">Terms of Service</a>
      <a href="/login">Sign In</a>
      <a href="/subscribe">Subscription</a>
    </div>
  </div>
</footer>
</body>
</html>`;
}
