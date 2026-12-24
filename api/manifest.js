// Tiplus : le manifeste de l'appli, propre à chaque boutique (nom, icône, adresse d'ouverture).
// /api/manifest?c=adresse-de-la-boutique, ou /api/manifest?pro=1 pour le comptoir du commerçant.
// Clé publique : elle est faite pour être visible, la base ne donne que la vitrine.
const U = process.env.TP_U || '', K = process.env.TP_K || '';

async function boutique(slug) {
  if (!/^https?:/.test(U) || !/^[a-z0-9-]{2,48}$/.test(slug || '')) return null;
  const c = new AbortController(), t = setTimeout(() => c.abort(), 4000);
  try {
    const h = { apikey: K, 'content-type': 'application/json' }; if (/^ey/.test(K)) h.authorization = 'Bearer ' + K;
    const r = await fetch(U + '/rest/v1/rpc/tiplus', { method: 'POST', headers: h, body: JSON.stringify({ f: 'boutique', p: { slug } }), signal: c.signal });
    const j = r.ok ? await r.json() : null; return j && !j.erreur ? j : null;
  } catch (e) { return null; } finally { clearTimeout(t); }
}
// « maskable » : Android découpe en rond, il lui faut un dessin plus au centre
const icones = (n, m = n) => [192, 512].flatMap((s) => [{ src: `/icones/bleu/${n}-${s}.png`, sizes: `${s}x${s}`, type: 'image/png', purpose: 'any' }, { src: `/icones/bleu/${m}-${s}.png`, sizes: `${s}x${s}`, type: 'image/png', purpose: 'maskable' }]);

// un nom court pour l'écran d'accueil : on enlève le métier, on ne coupe jamais un mot
function court(n) {
  let s = n.replace(/'/g, '’'); if (s.length <= 14) return s;
  const a = s.replace(/^(Boul)angerie (?=d)/, '$1. ').replace(/^(Bouch)erie (?=d)/, '$1. '); if (a.length <= 14) return a;
  s = s.replace(/^(Boulangerie|Boucherie|Pâtisserie|Charcuterie|Fleuriste)(-\S+)?( (du|de la|des|de|d’))? ?/i, '') || s; if (s.length <= 14) return s;
  const w = s.split(' '); let o = w.shift(); while (w.length && (o + ' ' + w[0]).length <= 14) o += ' ' + w.shift();
  return o.replace(/( (du|de|des|la|le|les|d’|et|&|aux?|à))+$/i, '').slice(0, 20);
}

module.exports = async function handler(req, res) {
  const q = req.query || {}, base = { lang: 'fr', dir: 'ltr', display: 'standalone', scope: '/', background_color: '#FAFBFB', theme_color: '#FAFBFB' }; let m;
  if (q.pro) {
    const j = /^[A-Z0-9]{8}$/.test(q.j || '') ? '&j=' + q.j : '';
    m = { ...base, id: '/?p=comptoir', name: 'Tiplus Comptoir', short_name: 'Comptoir', description: 'Les commandes de votre boutique, en direct.', start_url: '/?p=comptoir' + j, orientation: 'any', categories: ['business', 'food'], icons: icones('comptoir') };
    res.setHeader('Cache-Control', 'private, no-store');
  } else {
    const b = await boutique(String(q.c || ''));
    if (!b) { res.setHeader('Cache-Control', 'no-store'); return res.status(404).json({ error: 'inconnue' }); }
    const u = '/?c=' + b.slug, ic = b.icone ? [{ src: '/ph/' + b.icone, sizes: '512x512', type: /png$/.test(b.icone) ? 'image/png' : 'image/jpeg', purpose: 'any' }, { src: '/ph/' + b.icone, sizes: '512x512', type: /png$/.test(b.icone) ? 'image/png' : 'image/jpeg', purpose: 'maskable' }] : icones('tiplus', 'tiplus-plein');
    m = { ...base, id: u, name: b.nom, short_name: court(b.nom), description: `${b.nom} : commandez à l’avance, c’est prêt quand vous arrivez.`, start_url: u, orientation: 'portrait', categories: ['food', 'shopping'], icons: ic, shortcuts: [{ name: 'Commander', url: u + '&p=commander' }, { name: 'La Boutique', short_name: 'Boutique', url: u + '&p=boutique' }, { name: 'Mes commandes', short_name: 'Commandes', url: u + '&p=commandes' }] };
    res.setHeader('Cache-Control', 'public, max-age=0, s-maxage=300, stale-while-revalidate=86400');
  }
  res.setHeader('Content-Type', 'application/manifest+json; charset=utf-8'); res.status(200).send(JSON.stringify(m));
};
module.exports.boutique = boutique;
module.exports.court = court;
