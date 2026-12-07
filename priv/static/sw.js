// Skillpath service worker.
//
// Static files (CSS, JS, icons) are fetched from the network first and kept
// in a cache, so the installed app still has its look when the connection
// drops. Pages and LiveView traffic are never cached: they always come from
// the server, and a page request without a connection gets a short offline
// page instead.

const CACHE = "skillpath-v1"
const PRECACHE = ["/manifest.webmanifest", "/icons/icon-192.png", "/icons/icon-512.png"]
const STATIC = /^\/(assets|icons|images|fonts)\//

const OFFLINE_PAGE = `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="theme-color" content="#f97316">
<title>Offline · Skillpath</title>
<style>
  body { margin: 0; min-height: 100vh; display: grid; place-items: center;
         font-family: system-ui, sans-serif; background: #fafafa; color: #1f2937; }
  main { max-width: 22rem; padding: 2rem; text-align: center; }
  img { width: 4rem; height: 4rem; }
  h1 { font-size: 1.25rem; margin: 1rem 0 .5rem; }
  p { color: #6b7280; line-height: 1.5; }
  button { margin-top: 1rem; padding: .75rem 1.25rem; border: 0; border-radius: .75rem;
           background: #f97316; color: white; font-size: 1rem; cursor: pointer; }
</style>
</head>
<body>
<main>
  <img src="/icons/icon-192.png" alt="">
  <h1>You're offline</h1>
  <p>Skillpath needs a connection to load your profile and path.</p>
  <button onclick="location.reload()">Try again</button>
</main>
</body>
</html>`

self.addEventListener("install", event => {
  event.waitUntil(caches.open(CACHE).then(cache => cache.addAll(PRECACHE)))
  self.skipWaiting()
})

self.addEventListener("activate", event => {
  event.waitUntil(
    caches.keys()
      .then(keys => Promise.all(keys.filter(key => key !== CACHE).map(key => caches.delete(key))))
      .then(() => self.clients.claim())
  )
})

self.addEventListener("fetch", event => {
  const request = event.request
  const url = new URL(request.url)

  if (request.method !== "GET" || url.origin !== self.location.origin) return

  if (request.mode === "navigate") {
    event.respondWith(fetch(request).catch(offlinePage))
  } else if (STATIC.test(url.pathname) || PRECACHE.includes(url.pathname)) {
    event.respondWith(networkFirst(request))
  }
})

async function networkFirst(request) {
  try {
    const response = await fetch(request)
    if (response.ok) {
      const cache = await caches.open(CACHE)
      cache.put(request, response.clone())
    }
    return response
  } catch (_error) {
    return (await caches.match(request)) || Response.error()
  }
}

function offlinePage() {
  return new Response(OFFLINE_PAGE, {
    status: 503,
    headers: {"Content-Type": "text/html; charset=utf-8"},
  })
}
