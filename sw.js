// Tiplus : réseau d'abord pour les pages (toujours la dernière version), mais si le réseau
// traîne plus de 3 s (cave, sous-sol, une seule barre), on ouvre tout de suite la copie locale
// et la nouvelle version est enregistrée en arrière-plan pour la prochaine ouverture.
// C'est la stratégie « NetworkFirst + networkTimeoutSeconds » de Workbox (Google), écrite à la main.
// Préchargement de navigation : la page part sur le réseau pendant que ce script démarre.
// Icônes et images : copie locale d'abord. La vidéo du drapeau passe directement par le réseau.
const C='tiplus-demo-v11',HOME='index.html',F=['./',HOME,'manifest.webmanifest','icon-180.png','icon-192.png','icon-512.png'],WAIT=3000;
self.addEventListener('install',e=>{e.waitUntil(caches.open(C).then(c=>c.addAll(F)));self.skipWaiting()});
self.addEventListener('activate',e=>{e.waitUntil((async()=>{
  if(self.registration.navigationPreload){try{await self.registration.navigationPreload.enable()}catch(_){}}
  const k=await caches.keys();await Promise.all(k.filter(x=>x!==C).map(x=>caches.delete(x)));await self.clients.claim();
})())});
function keep(key,res){if(res&&res.ok){const cp=res.clone();caches.open(C).then(c=>c.put(key,cp))}return res}
self.addEventListener('fetch',e=>{
  const r=e.request;if(r.method!=='GET')return;
  const u=new URL(r.url);if(u.origin!==location.origin)return;
  if(u.pathname.endsWith('.mp4'))return; // vidéo : laissée au navigateur (lecture par morceaux sur iPhone)
  const nav=r.mode==='navigate'||u.pathname.endsWith('/')||u.pathname.endsWith('.html');
  const page=nav||u.pathname.endsWith('.webmanifest');
  if(page){
    const key=nav?HOME:r;
    e.respondWith((async()=>{
      const net=(async()=>{const pre=r.mode==='navigate'&&e.preloadResponse?await e.preloadResponse:null;return keep(key,pre||await fetch(r,{cache:'no-store'}))})();
      e.waitUntil(net.then(()=>{},()=>{}));
      const local=()=>caches.match(key,{ignoreSearch:true}).then(m=>m||caches.match(HOME));
      const slow=new Promise(ok=>setTimeout(ok,WAIT)).then(local);
      try{const first=await Promise.race([net,slow]);if(first)return first}catch(_){}
      try{return await net}catch(err){const m=await local();if(m)return m;throw err}
    })());
  }else{
    e.respondWith(caches.match(r).then(m=>m||fetch(r).then(res=>keep(r,res))));
  }
});
