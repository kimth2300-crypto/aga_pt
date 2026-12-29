// 오프라인에서도 열리도록 앱 파일과 콘텐츠를 저장해 둔다.
const CACHE = "fitcoach-v1";
const ASSETS = [
  "./", "index.html", "css/style.css",
  "js/app.js", "js/core.js", "js/store.js", "js/content.js",
  "manifest.webmanifest",
  "content/exercises_push.json", "content/exercises_pull.json", "content/exercises_legs.json",
  "content/exercises_home.json", "content/templates.json", "content/templates_home.json",
  "content/cardio.json", "content/quotes.json", "content/stretches.json",
];

self.addEventListener("install", (e) => {
  e.waitUntil(caches.open(CACHE).then((c) => c.addAll(ASSETS)).then(() => self.skipWaiting()));
});

self.addEventListener("activate", (e) => {
  e.waitUntil(
    caches.keys().then((keys) => Promise.all(keys.filter((k) => k !== CACHE).map((k) => caches.delete(k))))
      .then(() => self.clients.claim())
  );
});

// 새 버전이 있으면 받아 쓰고, 안 되면 저장해 둔 것으로 연다
self.addEventListener("fetch", (e) => {
  if (e.request.method !== "GET") return;
  e.respondWith(
    fetch(e.request)
      .then((res) => {
        const copy = res.clone();
        caches.open(CACHE).then((c) => c.put(e.request, copy)).catch(() => {});
        return res;
      })
      .catch(() => caches.match(e.request).then((r) => r ?? caches.match("index.html")))
  );
});
