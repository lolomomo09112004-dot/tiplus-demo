// Tiplus : /essai/boulangerie?nom=…&ville=…&l=… — le lien d'un essai, préparé pour un commerçant.
// Dans un message, l'aperçu montre le nom de sa boutique ; une personne est envoyée aussitôt dans l'appli.
// Rien n'est enregistré : tout ce que le lien contient est dans son adresse.
const esc = (s) => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
const propre = (s, n) => String(Array.isArray(s) ? s[0] : s || '').replace(/[\u0000-\u001f<>]/g, ' ').replace(/\s+/g, ' ').trim().slice(0, n);
// un nom de boutique, pas une adresse web : l'aperçu ne doit pas pouvoir servir à autre chose
const nomOK = (s) => s.length > 1 && !/https?:|www\.|\/\/|@|\.(com|fr|net|org|io|ru|xyz|top|info|me|co)\b/i.test(s);

module.exports = function handler(req, res) {
  const q = req.query || {}, m = ['boulangerie', 'boucherie', 'fleuriste'].includes(q.m) ? q.m : 'boulangerie';
  const nom = propre(q.nom, 40), ville = propre(q.ville, 40), l = /^[a-z0-9._-]{1,900}$/.test(q.l || '') ? q.l : '';
  const p = new URLSearchParams({ p: 'commercant', m }); if (nomOK(nom)) p.set('nom', nom); if (nom && ville && nomOK(ville)) p.set('ville', ville); if (/^[0-9A-Fa-f]{6}$/.test(q.t || '')) p.set('t', q.t); if (l) p.set('l', l);
  const but = '/?' + p, hote = 'https://' + (req.headers['x-forwarded-host'] || req.headers.host || 'tiplus-demo.vercel.app');
  const t = nomOK(nom) ? nom + ' : votre appli à essayer' : 'Votre appli à essayer', d = 'Votre nom, vos produits, votre comptoir. Rien n’est en ligne : vous pouvez tout toucher.';
  res.setHeader('Content-Type', 'text/html; charset=utf-8');
  res.setHeader('Cache-Control', 'public, max-age=0, s-maxage=3600');
  res.status(200).send(`<!doctype html><html lang="fr"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>${esc(t)}</title><meta name="description" content="${esc(d)}"><meta name="robots" content="noindex"><meta name="theme-color" content="#FAFBFB"><meta property="og:type" content="website"><meta property="og:locale" content="fr_FR"><meta property="og:site_name" content="Tiplus"><meta property="og:title" content="${esc(t)}"><meta property="og:description" content="${esc(d)}"><meta property="og:image" content="${esc(hote)}/partage-${m}.jpg?v=2"><meta property="og:image:width" content="1200"><meta property="og:image:height" content="630"><meta name="twitter:card" content="summary_large_image"><meta http-equiv="refresh" content="0;url=${esc(but)}"><script>location.replace(${JSON.stringify(but).replace(/</g, '\\u003c')})</script><style>body{margin:0;min-height:100vh;display:grid;place-items:center;background:#F1F4F5;font:17px/1.4 -apple-system,system-ui,sans-serif}a{color:#0B52B8}</style></head><body><p><a href="${esc(but)}">Ouvrir l’essai</a></p></body></html>`);
};
