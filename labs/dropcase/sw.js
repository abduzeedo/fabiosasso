const CACHE = 'dropcase-posters-43';
const files = [
  './',
  './index.html',
  './style.css',
  './icon.svg',
  './manifest.json',
  './game.mjs',
  './rankings.mjs',
  './release/privacy.html',
  './assets/ranking.json',
  './assets/menu-star.png',
  './assets/menu-cup.png',
  './assets/menu-help.png',
  './assets/menu-book.png',
  './assets/menu-info.png',
  './assets/menu-gear.png',
  './gestures.mjs',
  './motion.mjs',
  './wobble.mjs',
  './readouts.mjs',
  './interlude.mjs',
  './type.mjs?v=9',
  './posters.mjs',
  './physics.mjs',
  './rules.mjs',
  './sound.mjs',
  './journal.mjs',
  './assets/glossary.gz?v=13',
  './assets/guide.json',
  './assets/dictionary-credits.txt',
  './assets/wordnet-LICENSE.txt',
  './assets/words-LICENSE.txt',
  './assets/fredoka-LICENSE.txt',
  './assets/barlow-semi-condensed-LICENSE.txt',
  './assets/anton-LICENSE.txt',
  './assets/ibm-plex-mono-LICENSE.txt',
  './vendor/three-LICENSE.txt',
  './assets/cues/move.wav',
  './assets/cues/flip.wav',
  './assets/cues/land.wav',
  './assets/cues/pop.wav',
  './assets/cues/score.wav',
  './assets/words.txt?v=12',
  './assets/plastic.png',
  './assets/relief-grid.png',
  './assets/normals.png',
  './assets/shadows.png',
  './assets/relief-shadows.png',
  './assets/posters.json?v=7',
  './assets/gloss.woff2',
  './assets/relief.woff2',
  './assets/punch.woff2',
  './assets/mono.woff2',
  './vendor/three.core.min.js',
  './vendor/three.webgpu.min.js',
];
const assets = new Set(files.map((file) => new URL(file, self.location.href).href));
self.addEventListener('install', (event) => {
  event.waitUntil(
    caches
      .open(CACHE)
      .then((cache) => cache.addAll(files.map((url) => new Request(url, { cache: 'no-cache' }))))
      .then(() => self.skipWaiting()),
  );
});
self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches
      .keys()
      .then((names) =>
        Promise.all(
          names
            .filter(
              (name) =>
                (name.startsWith('lettrix-type-case-') ||
                  name.startsWith('lettrix-posters-') ||
                  name.startsWith('dropcase-posters-') ||
                  name === 'letris-v2') &&
                name !== CACHE,
            )
            .map((name) => caches.delete(name)),
        ),
      )
      .then(() => self.clients.claim()),
  );
});
self.addEventListener('fetch', (event) => {
  const request = event.request;
  const url = new URL(request.url);
  if (request.mode === 'navigate') url.searchParams.delete('poster');
  if (request.method !== 'GET' || !assets.has(url.href)) return;
  event.respondWith(
    (async () => {
      const cache = await caches.open(CACHE);
      // This file ships with the cache version and is several MB compressed.
      if (url.pathname.endsWith('/assets/glossary.gz')) {
        const saved = await cache.match(url.href);
        if (saved) return saved;
      }
      try {
        const response = await fetch(request, { cache: 'no-cache' });
        if (response.ok) await cache.put(url.href, response.clone()).catch(() => {});
        return response;
      } catch {
        return (await cache.match(url.href)) || Response.error();
      }
    })(),
  );
});
