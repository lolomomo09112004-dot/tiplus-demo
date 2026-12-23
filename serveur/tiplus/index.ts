// Tiplus — la fonction en ligne : notifications sur les téléphones (Web Push) et ménage des photos retirées.
// Aucune dépendance : le chiffrement (RFC 8291) et la signature (RFC 8292) utilisent la cryptographie du moteur.
// Elle ne reçoit qu’un numéro d’envoi, tiré au hasard par la base et utilisable une seule fois : l’appeler sans ce numéro ne fait rien.
const E = (k: string) => Deno.env.get(k) ?? "";
const URL0 = E("SUPABASE_URL");
let KEYS: string[] = [];
try { const o = JSON.parse(E("SUPABASE_SECRET_KEYS") || "{}"); KEYS = Object.values(o) as string[]; } catch { /* anciennes clés seulement */ }
if (E("SUPABASE_SERVICE_ROLE_KEY")) KEYS.push(E("SUPABASE_SERVICE_ROLE_KEY"));
const heads = (k: string): Record<string, string> => k.startsWith("sb_") ? { apikey: k } : { apikey: k, authorization: "Bearer " + k };
async function api(path: string, init: RequestInit = {}): Promise<Response> {
  let r = new Response(null, { status: 500 });
  for (const k of KEYS) { r = await fetch(URL0 + path, { ...init, headers: { ...(init.headers as Record<string, string> || {}), ...heads(k) } }); if (r.status !== 401 && r.status !== 403) break; }
  return r;
}
async function srv(f: string, p: unknown = {}) {
  const r = await api("/rest/v1/rpc/tiplus_srv", { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ f, p }) });
  if (!r.ok) throw new Error("base " + r.status); return await r.json();
}
const enc = (s: string) => new TextEncoder().encode(s);
const b64 = (b: ArrayBuffer | Uint8Array) => btoa(String.fromCharCode(...new Uint8Array(b as ArrayBuffer))).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
const un64 = (s: string) => Uint8Array.from(atob(s.replace(/-/g, "+").replace(/_/g, "/")), (c) => c.charCodeAt(0));
function cat(...a: Uint8Array[]) { const o = new Uint8Array(a.reduce((n, x) => n + x.length, 0)); let i = 0; for (const x of a) { o.set(x, i); i += x.length; } return o; }
const EC = { name: "ECDH", namedCurve: "P-256" };
async function hkdf(salt: Uint8Array, ikm: Uint8Array, info: Uint8Array, n: number) {
  const k = await crypto.subtle.importKey("raw", ikm, "HKDF", false, ["deriveBits"]);
  return new Uint8Array(await crypto.subtle.deriveBits({ name: "HKDF", hash: "SHA-256", salt, info }, k, n * 8));
}
// message chiffré pour un téléphone : lui seul peut le lire, pas le service qui le transporte
export async function chiffre(p256dh: string, auth: string, texte: string, essai?: { salt: Uint8Array; pair: CryptoKeyPair }) {
  const ua = un64(p256dh), salt = essai?.salt ?? crypto.getRandomValues(new Uint8Array(16));
  const pair = essai?.pair ?? await crypto.subtle.generateKey(EC, true, ["deriveBits"]) as CryptoKeyPair;
  const as = new Uint8Array(await crypto.subtle.exportKey("raw", pair.publicKey));
  const pub = await crypto.subtle.importKey("raw", ua, EC, false, []);
  const sec = new Uint8Array(await crypto.subtle.deriveBits({ name: "ECDH", public: pub }, pair.privateKey, 256));
  const ikm = await hkdf(un64(auth), sec, cat(enc("WebPush: info\0"), ua, as), 32);
  const cek = await hkdf(salt, ikm, enc("Content-Encoding: aes128gcm\0"), 16), nonce = await hkdf(salt, ikm, enc("Content-Encoding: nonce\0"), 12);
  const key = await crypto.subtle.importKey("raw", cek, "AES-GCM", false, ["encrypt"]);
  const ct = new Uint8Array(await crypto.subtle.encrypt({ name: "AES-GCM", iv: nonce }, key, cat(enc(texte), new Uint8Array([2]))));
  return cat(salt, new Uint8Array([0, 0, 16, 0, 65]), as, ct);
}
async function cles() {
  let c = await srv("cles");
  if (!c.pub || !c.jwk) { // première fois : la paire de clés naît ici et ne quitte jamais la base
    const p = await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign"]) as CryptoKeyPair;
    c = await srv("cles", { pub: b64(await crypto.subtle.exportKey("raw", p.publicKey)), jwk: JSON.stringify(await crypto.subtle.exportKey("jwk", p.privateKey)) });
  }
  return c as { pub: string; jwk: string; sujet: string };
}
async function envoyer(id: string) {
  const [c, x] = await Promise.all([cles(), srv("envoi", { id })]); if (!x.l.length) return { envoyes: 0 };
  const priv = await crypto.subtle.importKey("jwk", JSON.parse(c.jwk), { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  const ch = x.charge, but = c.sujet.replace(/\/$/, "") + "/" + (ch.u || "");
  const texte = JSON.stringify({ web_push: 8030, notification: { title: ch.t, body: ch.b, navigate: but, tag: ch.tag, lang: "fr" }, t: ch.t, b: ch.b, u: ch.u, tag: ch.tag, g: x.genre });
  const jetons = new Map<string, Promise<string>>(), morts: string[] = []; let ok = 0;
  const jeton = (o: string) => { if (!jetons.has(o)) jetons.set(o, (async () => { const t = b64(enc(JSON.stringify({ typ: "JWT", alg: "ES256" }))) + "." + b64(enc(JSON.stringify({ aud: o, exp: Math.floor(Date.now() / 1000) + 43200, sub: c.sujet }))); return t + "." + b64(await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, priv, enc(t))); })()); return jetons.get(o)!; };
  const file = x.l.slice(); async function un() { for (let a; (a = file.pop());) try {
    const r = await fetch(a.e, { method: "POST", signal: AbortSignal.timeout(8000), headers: { authorization: "vapid t=" + await jeton(new URL(a.e).origin) + ", k=" + c.pub, "content-encoding": "aes128gcm", "content-type": "application/octet-stream", ttl: x.genre === "fournee" ? "3600" : "14400", urgency: x.genre === "fournee" ? "normal" : "high", topic: b64(enc(String(ch.tag || "t").slice(0, 20))) }, body: await chiffre(a.k, a.a, texte) });
    if (r.ok) ok++; else if (r.status === 404 || r.status === 410) morts.push(a.e); await r.body?.cancel();
  } catch { /* ce téléphone ne répond pas : les autres reçoivent quand même */ } }
  await Promise.all(Array.from({ length: 12 }, un)); if (morts.length) await srv("morts", { l: morts }); return { envoyes: ok, morts: morts.length };
}
async function menage() { const { l } = await srv("ordures"); if (!l.length) return 0; const r = await api("/storage/v1/object/photos", { method: "DELETE", headers: { "content-type": "application/json" }, body: JSON.stringify({ prefixes: l }) }); if (r.ok) await srv("jetees", { l }); await r.body?.cancel(); return l.length; }
const CORS = { "access-control-allow-origin": "*", "access-control-allow-headers": "apikey, authorization, content-type, x-client-info", "access-control-allow-methods": "POST, OPTIONS", "access-control-max-age": "86400" };
const dit = (o: unknown, s = 200) => new Response(JSON.stringify(o), { status: s, headers: { ...CORS, "content-type": "application/json" } });
Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: CORS });
  if (req.method !== "POST") return dit({ ok: true });
  try {
    const n = new URL(req.url).searchParams.get("photo");
    if (n) { // chemin de secours pour déposer une photo : même règle, un nom réservé par la base
      const t = req.headers.get("content-type") || "", o = await req.arrayBuffer(); if (!/^image\/(jpeg|png)$/.test(t) || o.byteLength > 1500000 || !/^[0-9a-f]{12}\/[\w-]{10,40}\.(jpg|png)$/.test(n)) return dit({ erreur: "photo" }, 400);
      if (!(await srv("depot", { n })).ok) return dit({ erreur: "photo" }, 403);
      const r = await api("/storage/v1/object/photos/" + n, { method: "POST", headers: { "content-type": t, "cache-control": "max-age=31536000" }, body: o }); return dit({ ok: r.ok || r.status === 409 }, r.ok || r.status === 409 ? 200 : 502);
    }
    const p = await req.json().catch(() => ({}));
    if (p.envoi && /^[0-9a-f-]{36}$/.test(p.envoi)) { const r = await envoyer(p.envoi); if (Math.random() < .1) await menage(); return dit(r); }
    if (p.menage) return dit({ jetees: await menage() });
    const c = await cles(); return dit({ pub: c.pub });
  } catch (e) { console.error(String(e)); return dit({ erreur: "serveur" }, 500); }
});
