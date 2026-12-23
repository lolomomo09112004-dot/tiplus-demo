// Tiplus : réseau d'abord pour l'appli (toujours la dernière version), mais si le réseau
// traîne plus de 3 s (cave, sous-sol, une seule barre), on ouvre tout de suite la copie locale
// et la nouvelle version est enregistrée en arrière-plan pour la prochaine ouverture.
// C'est la stratégie « NetworkFirst + networkTimeoutSeconds » de Workbox (Google), écrite à la main.
// Préchargement de navigation : la page part sur le réseau pendant que ce script démarre.
// Icônes et images : copie locale d'abord. La vidéo du drapeau et les appels à /api passent directement par le réseau.
// Les pages légales ont chacune leur copie : elles ne remplacent jamais celle de l'appli.
const C='tiplus-demo-v19',HOME='./',F=[HOME,'manifest.webmanifest','icon-180.png','icon-192.png','icon-512.png','lecteur-qr.js','photos/devanture.webp','photos/une-boulangerie.webp','photos/vapeur-1.webp','photos/vapeur-2.webp','photos/vapeur-3.webp','photos/s/croissant.webp','photos/s/levain.webp','photos/s/macarons.webp','photos/s/panier-soir.webp','photos/fraisier.webp','photos/croissant-nuit.webp','photos/kouign-amann.webp','photos/buche.webp'],WAIT=3000;
const APP=new URL('./',self.location).pathname;
self.addEventListener('install',e=>{e.waitUntil((async()=>{const c=await caches.open(C);await c.add(HOME);await Promise.all(F.slice(1).map(f=>c.add(f).catch(()=>{})))})());self.skipWaiting()});
self.addEventListener('activate',e=>{e.waitUntil((async()=>{
  if(self.registration.navigationPreload){try{await self.registration.navigationPreload.enable()}catch(_){}}
  const k=await caches.keys();await Promise.all(k.filter(x=>x!==C).map(x=>caches.delete(x)));await self.clients.claim();
})())});
function keep(key,res){if(res&&res.ok&&!res.redirected){const cp=res.clone();caches.open(C).then(c=>c.put(key,cp))}return res}
self.addEventListener('fetch',e=>{
  const r=e.request;if(r.method!=='GET')return;
  const u=new URL(r.url);if(u.origin!==location.origin)return;
  if(u.pathname.endsWith('.mp4')||u.pathname.includes('/api/')||u.pathname.endsWith('version.json'))return;
  const app=u.pathname===APP||u.pathname===APP+'index.html',nav=r.mode==='navigate';
  if(app||nav||u.pathname.endsWith('.webmanifest')){
    const key=app?HOME:u.origin+u.pathname;
    e.respondWith((async()=>{
      const net=(async()=>{const pre=nav&&e.preloadResponse?await e.preloadResponse:null;return keep(key,pre||await fetch(r,{cache:'no-store'}))})();
      e.waitUntil(net.then(()=>{},()=>{}));
      const local=()=>caches.match(key,{ignoreSearch:true});
      const slow=new Promise(ok=>setTimeout(ok,WAIT)).then(local);
      try{const first=await Promise.race([net,slow]);if(first)return first}catch(_){}
      try{return await net}catch(err){const m=await local()||(nav?await caches.match(HOME):null);if(m)return m;throw err}
    })());
  }else{
    e.respondWith(caches.match(r).then(m=>m||fetch(r).then(res=>keep(r,res))));
  }
});
// l'appli, une fois ouverte et tranquille, demande de garder les vignettes de la Boutique : elle se parcourt ensuite sans réseau
self.addEventListener('message',e=>{const L=e.data&&e.data.garder;if(!Array.isArray(L))return;e.waitUntil((async()=>{const c=await caches.open(C);for(const f of L.slice(0,80)){const u=new URL(f,self.location);if(u.origin!==location.origin||!u.pathname.includes('/photos/'))continue;if(!await c.match(u.href))try{const r=await fetch(u.href);if(r.ok)await c.put(u.href,r)}catch(_){return}}})())});
// toucher une notification ouvre l'appli
self.addEventListener('notificationclick',e=>{e.notification.close();e.waitUntil((async()=>{const l=await self.clients.matchAll({type:'window',includeUncontrolled:true});if(l.length)return l[0].focus();return self.clients.openWindow('./?p=commandes')})())});
