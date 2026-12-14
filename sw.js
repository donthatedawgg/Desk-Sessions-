/* Desk Sessions test build: repeat launches start from the phone's cache.
   The page itself is checked online first so updates show up right away; game files (models, textures, sounds) come from the cache and refresh in the background. */
const C = 'ds-v1';
self.addEventListener('install', e => self.skipWaiting());
self.addEventListener('activate', e => e.waitUntil(
  caches.keys().then(ks => Promise.all(ks.filter(k => k !== C).map(k => caches.delete(k)))).then(() => self.clients.claim())
));
self.addEventListener('fetch', e => {
  const r = e.request;
  if (r.method !== 'GET' || new URL(r.url).origin !== location.origin) return;
  if (r.headers.has('range') || r.destination === 'audio' || r.destination === 'video') return;   /* streamed music stays with the browser */
  const page = r.mode === 'navigate' || /\/(index\.html)?$/.test(new URL(r.url).pathname);
  if (page) {
    e.respondWith(fetch(r).then(res => { const c = res.clone(); caches.open(C).then(x => x.put(r, c)); return res; })
      .catch(() => caches.match(r).then(m => m || caches.match('./index.html'))));
    return;
  }
  e.respondWith(caches.open(C).then(x => x.match(r).then(m => {
    const net = fetch(r).then(res => { if (res && res.ok && res.status === 200) x.put(r, res.clone()); return res; }).catch(() => m);
    return m || net;
  })));
});
