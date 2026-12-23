// Tiplus : formulaire de contact et renonciation au contrat (fonction serverless Vercel).
//
// Pour l'activer : Vercel > projet > Settings > Environment Variables, puis redéployer.
//   RESEND_API_KEY  clé du service d'envoi d'e-mails (resend.com)
//   CONTACT_TO      adresse qui reçoit les messages
//   CONTACT_FROM    expéditeur, sur un domaine validé chez Resend, ex. : Tiplus <bonjour@votre-domaine.fr>
// Sans ces trois réglages, la fonction répond 503 et l'appli dit clairement que le message n'est pas parti.

const U = process.env.TP_U || '', K = process.env.TP_K || ''; // la base, quand les comptes sont ouverts
const PER_IP = 5;                // messages par adresse IP…
const WINDOW = 10 * 60 * 1000;   // …toutes les 10 minutes (par instance)
const TOPICS = { cmd: 'Ma commande', shop: 'La boutique', app: "L'appli", bug: 'Un problème', idee: 'Une idée', don: 'Mes données', pro: 'Je suis commerçant', retractation: 'Renonciation au contrat' };
const MAIL = /^[^\s@<>"']+@[^\s@<>"']+\.[^\s@<>"']{2,}$/;
const hits = new Map();

const line = (v, n) => String(v == null ? '' : v).replace(/[\r\n\t\u0000-\u001f]+/g, ' ').trim().slice(0, n);
const text = (v, n) => String(v == null ? '' : v).replace(/\r\n?/g, '\n').replace(/[\u0000-\u0008\u000b-\u001f]/g, '').trim().slice(0, n);

async function send(key, mail) {
  const ctl = new AbortController();
  const timer = setTimeout(() => ctl.abort(), 8000);
  try {
    const r = await fetch('https://api.resend.com/emails', {
      method: 'POST',
      headers: { authorization: 'Bearer ' + key, 'content-type': 'application/json' },
      body: JSON.stringify(mail),
      signal: ctl.signal
    });
    return r.ok;
  } catch (e) { return false; } finally { clearTimeout(timer); }
}

module.exports = async function handler(req, res) {
  res.setHeader('Cache-Control', 'no-store');
  if (req.method !== 'POST') { res.setHeader('Allow', 'POST'); res.status(405).json({ error: 'method' }); return; }

  const origin = String(req.headers.origin || '');
  const host = String(req.headers['x-forwarded-host'] || req.headers.host || '');
  if (!origin || origin.replace(/^https?:\/\//, '') !== host) { res.status(403).json({ error: 'origin' }); return; }

  let b = req.body;
  if (typeof b === 'string') { try { b = JSON.parse(b); } catch (e) { b = {}; } }
  b = b && typeof b === 'object' ? b : {};

  // champ piège : invisible pour une personne, rempli par les robots
  if (line(b.site, 10)) { res.status(200).json({ ok: true }); return; }

  const topic = Object.prototype.hasOwnProperty.call(TOPICS, b.topic) ? b.topic : '';
  const email = line(b.email, 120), name = line(b.name, 60), order = line(b.order, 80), shop = line(b.shop, 60), diag = line(b.diag, 200);
  const message = topic === 'retractation' ? 'Je renonce au contrat ' + order + '.' : text(b.message, 1500);
  if (!topic || !MAIL.test(email) || message.length < 5 || (topic === 'retractation' && (!name || !order))) { res.status(400).json({ error: 'invalid' }); return; }

  const key = process.env.RESEND_API_KEY, to = process.env.CONTACT_TO, from = process.env.CONTACT_FROM;
  const mail = key && to && from, base = topic !== 'retractation' && /^https:/.test(U);
  if (!mail && !base) { res.status(503).json({ error: 'off' }); return; }

  const ip = String(req.headers['x-forwarded-for'] || '').split(',')[0].trim() || 'inconnu';
  const now = Date.now();
  const recent = (hits.get(ip) || []).filter((t) => now - t < WINDOW);
  if (recent.length >= PER_IP) { res.status(429).json({ error: 'slow' }); return; }
  recent.push(now); hits.set(ip, recent);
  if (hits.size > 5000) hits.clear();

  // sans e-mail réglé, le message arrive au comptoir du fondateur
  if (!mail) {
    const ctl = new AbortController(), timer = setTimeout(() => ctl.abort(), 8000);
    try {
      const h = { apikey: K, 'content-type': 'application/json' }; if (/^ey/.test(K)) h.authorization = 'Bearer ' + K;
      const r = await fetch(U + '/rest/v1/rpc/tiplus', { method: 'POST', headers: h, signal: ctl.signal, body: JSON.stringify({ f: 'contact', p: { sujet: topic, nom: name, email, texte: message, infos: [order && 'Commande n° ' + order, diag].filter(Boolean).join(' · '), slug: '' } }) });
      const j = r.ok ? await r.json() : {};
      if (j.ok) res.status(200).json({ ok: true, ref: j.ref }); else res.status(j.erreur === 'trop' ? 429 : 502).json({ error: 'upstream' });
    } catch (e) { res.status(502).json({ error: 'upstream' }); } finally { clearTimeout(timer); }
    return;
  }

  const ref = 'TP-' + now.toString(36).toUpperCase().slice(-6) + Math.floor(Math.random() * 36).toString(36).toUpperCase();
  const when = new Date(now).toLocaleString('fr-FR', { timeZone: 'Europe/Paris', dateStyle: 'long', timeStyle: 'short' });
  const head = ['Sujet : ' + TOPICS[topic], 'Référence : ' + ref, 'Reçu le : ' + when, shop && 'Boutique : ' + shop, order && 'Commande ou contrat : ' + order, name && 'De : ' + name, 'E-mail : ' + email].filter(Boolean);
  const lines = head.join('\n') + '\n\n' + message + (diag ? '\n\n' + diag : '');

  const ok = await send(key, { from, to: [to], reply_to: email, subject: '[Tiplus] ' + TOPICS[topic] + ' · ' + ref, text: lines });
  if (!ok) { res.status(502).json({ error: 'upstream' }); return; }

  // la loi demande un accusé de réception daté pour une renonciation
  if (topic === 'retractation') {
    await send(key, { from, to: [email], reply_to: to, subject: 'Votre renonciation est bien reçue · ' + ref,
      text: 'Bonjour ' + name + ',\n\nVotre renonciation au contrat « ' + order + ' » a été reçue le ' + when + ' (heure de Paris).\nRéférence : ' + ref + '\n\nLe remboursement est effectué sous 14 jours, avec le moyen de paiement utilisé à l’achat.\n\nTiplus' });
  }
  res.status(200).json({ ok: true, ref });
};
