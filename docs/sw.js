// Keeps the app's files on the phone, so that it opens without internet.
// Change VERSION with every new version of the app; open pages then offer "Update".
const VERSION = 'ams-3';
const FILES = ['./', 'style.css', 'manifest.webmanifest', 'icons/icon-180.png', 'icons/icon-192.png', 'icons/icon-512.png', 'js/app.js', 'js/excel.js',
  'js/lists.js', 'js/model.js', 'js/pdf.js', 'js/privacy.js', 'js/reports.js', 'js/store.js', 'js/ui.js', 'js/word.js', 'js/zip.js'];

addEventListener('install', event => event.waitUntil(caches.open(VERSION)
  .then(cache => cache.addAll(FILES.map(f => new Request(f, { cache: 'reload' }))))));

addEventListener('activate', event => event.waitUntil(caches.keys()
  .then(keys => Promise.all(keys.filter(k => k.startsWith('ams-') && k !== VERSION).map(k => caches.delete(k))))));

addEventListener('message', event => { if (event.data === 'update') skipWaiting(); });

addEventListener('fetch', event => {
  if (event.request.method !== 'GET') return;
  event.respondWith(caches.open(VERSION).then(async cache =>
    await cache.match(event.request.mode === 'navigate' ? './' : event.request) ?? fetch(event.request)));
});
