// Tiplus : /c/adresse-de-la-boutique — l'adresse courte à partager.
// Un robot (Messages, WhatsApp, Instagram) y lit le nom et la photo de la boutique ; une personne est envoyée aussitôt dans l'appli.
const { boutique } = require('./manifest.js');
const esc = (s) => String(s == null ? '' : s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
const METIER = { boulangerie: 'Boulangerie', boucherie: 'Boucherie', fleuriste: 'Fleuriste' };

module.exports = async function handler(req, res) {
  const q = req.query || {}, slug = String(q.slug || '').toLowerCase().replace(/[^a-z0-9-]/g, '').slice(0, 48);
  const i = /^[a-z0-9._-]{3,900}$/.test(q.panier || '') ? '&panier=' + q.panier : /^[a-z0-9-]{1,48}$/.test(q.i || '') ? '&p=boutique&i=' + q.i : /^[a-z]{3,12}$/.test(q.p || '') ? '&p=' + q.p : '';
  const b = slug ? await boutique(slug) : null, but = '/?c=' + (b ? b.slug : slug) + i, hote = 'https://' + (req.headers['x-forwarded-host'] || req.headers.host || 'tiplus-demo.vercel.app');
  const nom = b ? b.nom : 'Votre commerce de quartier', d = b ? `${METIER[b.tpl]}${b.ville ? ' à ' + b.ville : ''}. Commandez à l’avance, c’est prêt quand vous arrivez.` : 'Commandez à l’avance, c’est prêt quand vous arrivez.';
  const p = b && (b.p || []).find((x) => x.id === b.top && x.g) || b && (b.p || []).find((x) => x.g), img = b && b.photo ? hote + '/ph/' + b.photo : p ? hote + '/ph/' + p.g : hote + '/partage.jpg';
  res.setHeader('Content-Type', 'text/html; charset=utf-8');
  res.setHeader('Cache-Control', b ? 'public, max-age=0, s-maxage=120, stale-while-revalidate=3600' : 'no-store');
  res.status(200).send(`<!doctype html><html lang="fr"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>${esc(nom)}</title><meta name="description" content="${esc(d)}"><meta name="robots" content="noindex"><meta name="theme-color" content="#FAFBFB"><meta property="og:type" content="website"><meta property="og:locale" content="fr_FR"><meta property="og:site_name" content="${esc(nom)}"><meta property="og:title" content="${esc(nom)}"><meta property="og:description" content="${esc(d)}"><meta property="og:image" content="${esc(img)}"><meta name="twitter:card" content="summary_large_image"><meta http-equiv="refresh" content="0;url=${esc(but)}"><script>location.replace(${JSON.stringify(but).replace(/</g, '\\u003c')})</script><style>body{margin:0;min-height:100vh;display:grid;place-items:center;background:#F1F4F5;font:17px/1.4 -apple-system,system-ui,sans-serif;color:#0F1819}a{color:#0B52B8}</style></head><body><p><a href="${esc(but)}">Ouvrir ${esc(nom)}</a></p></body></html>`);
};
