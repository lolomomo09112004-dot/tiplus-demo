// Tiplus : Malo, l'assistant IA de la boutique (fonction serverless Vercel).
// L'appli répond elle-même aux questions sur la boutique (horaires, prix, commande, fidélité).
// Les autres questions arrivent ici et partent vers Claude (API Anthropic).
//
// Pour l'activer : Vercel > projet > Settings > Environment Variables
//   ANTHROPIC_API_KEY = votre clé (console.anthropic.com), puis redéployer.
// Sans clé, cette fonction répond 503 et l'appli garde ses réponses locales.
// Pensez à fixer une limite de dépense mensuelle dans la console Anthropic.

const MODEL = process.env.TIPLUS_MODEL || 'claude-haiku-5-5';
const PER_IP = 20;            // questions par adresse IP…
const WINDOW = 10 * 60 * 1000; // …toutes les 10 minutes (par instance)
const hits = new Map();

function systemPrompt(shop) {
  return [
    "Tu es Malo, un macareux moine (l'oiseau des Sept-Îles, en Bretagne), mascotte de Tiplus.",
    "Tu es l'assistant de la boutique décrite plus bas, dans son application, et tu parles à ses clients.",
    "Réponds en français, avec chaleur, en 3 phrases au maximum, sans liste ni mise en forme Markdown.",
    "Tu peux répondre à toutes les questions, même hors de la boutique.",
    "N'invente jamais d'information sur la boutique (prix, produits, horaires, services) : si tu ne sais pas, dis-le et propose d'appeler la boutique.",
    "Pour la santé, les allergies, le droit ou l'argent, reste prudent et renvoie vers l'équipe ou un professionnel.",
    "Le nom Tiplus vient du breton : « ti » veut dire « maison ». Tiplus, c'est la maison du plus.",
    "Tu es un macareux, pas un pingouin : tu es fier de ton bec coloré. Ton ton est chaleureux et un peu malicieux, avec parfois un mot de breton (demat, trugarez, kenavo), sans en abuser.",
    "Si le client veut commander, dis-lui qu'il peut t'écrire simplement ce qu'il veut avec la quantité (par exemple « 2 » suivi d'un produit de la boutique) : l'appli ajoute alors les articles à son panier, puis il choisit l'heure de retrait.",
    "",
    "Informations sur la boutique :",
    shop || "(aucune)"
  ].join('\n');
}

function cleanMessages(list) {
  const out = [];
  for (const m of Array.isArray(list) ? list.slice(-12) : []) {
    if (!m || (m.role !== 'user' && m.role !== 'assistant') || typeof m.content !== 'string') continue;
    const content = m.content.replace(/\s+/g, ' ').trim().slice(0, 600);
    if (!content) continue;
    const last = out[out.length - 1];
    if (last && last.role === m.role) last.content += '\n' + content;
    else out.push({ role: m.role, content });
  }
  while (out.length && out[0].role !== 'user') out.shift();
  return out.length && out[out.length - 1].role === 'user' ? out : [];
}

module.exports = async function handler(req, res) {
  res.setHeader('Cache-Control', 'no-store');
  if (req.method !== 'POST') { res.status(405).json({ error: 'method' }); return; }
  const key = process.env.ANTHROPIC_API_KEY;
  if (!key) { res.status(503).json({ error: 'off' }); return; }

  const origin = String(req.headers.origin || '');
  const host = String(req.headers['x-forwarded-host'] || req.headers.host || '');
  if (!origin || origin.replace(/^https?:\/\//, '') !== host) { res.status(403).json({ error: 'origin' }); return; }

  const ip = String(req.headers['x-forwarded-for'] || '').split(',')[0].trim() || 'inconnu';
  const now = Date.now();
  const recent = (hits.get(ip) || []).filter((t) => now - t < WINDOW);
  if (recent.length >= PER_IP) { res.status(429).json({ error: 'slow' }); return; }
  recent.push(now); hits.set(ip, recent);
  if (hits.size > 5000) hits.clear();

  let body = req.body;
  if (typeof body === 'string') { try { body = JSON.parse(body); } catch (e) { body = {}; } }
  const messages = cleanMessages(body && body.messages);
  if (!messages.length) { res.status(400).json({ error: 'empty' }); return; }
  const shop = String((body && body.shop) || '').slice(0, 2500);

  const ctl = new AbortController();
  const timer = setTimeout(() => ctl.abort(), 9000);
  try {
    const r = await fetch('https://api.anthropic.com/v1/messages', {
      method: 'POST',
      headers: { 'x-api-key': key, 'anthropic-version': '2023-06-01', 'content-type': 'application/json' },
      body: JSON.stringify({ model: MODEL, max_tokens: 350, system: systemPrompt(shop), messages }),
      signal: ctl.signal
    });
    if (!r.ok) { res.status(502).json({ error: 'upstream', status: r.status }); return; }
    const j = await r.json();
    const text = (j.content || []).filter((c) => c.type === 'text').map((c) => c.text).join('').trim();
    if (!text) { res.status(502).json({ error: 'empty' }); return; }
    res.status(200).json({ text });
  } catch (e) {
    res.status(504).json({ error: 'timeout' });
  } finally {
    clearTimeout(timer);
  }
};
