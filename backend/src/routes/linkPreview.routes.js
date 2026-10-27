const router = require('express').Router();
const auth = require('../middleware/auth.middleware');
const { parseVideoLink } = require('../utils/videoLink');
const cache = new Map();
const pending = new Map();
const limits = new Map();

router.get('/', auth, async (req, res) => {
  const info = parseVideoLink(String(req.query.url || '').slice(0, 2048));
  if (!info) return res.json(null);
  res.set('Cache-Control', 'private, max-age=300');
  const key = `${info.provider}:${info.id}`;
  const cached = cache.get(key);
  if (cached && cached.expires > Date.now()) return res.json({ ...cached.value, vertical: info.vertical });
  const minute = Math.floor(Date.now() / 60000);
  const userKey = req.user.id;
  const limit = limits.get(userKey);
  const count = limit?.minute === minute ? limit.count + 1 : 1;
  if (count > 60) return res.status(429).json({ message: 'Too many preview requests' });
  if (limits.size > 10000) limits.clear();
  limits.set(userKey, { minute, count });
  try {
    if (!pending.has(key)) {
      const work = (async () => {
        // Only fixed oEmbed providers are contacted; no arbitrary URL fetching.
        const endpoint = info.provider === 'YouTube'
          ? 'https://www.youtube.com/oembed' : 'https://vimeo.com/api/oembed.json';
        const response = await fetch(`${endpoint}?format=json&url=${encodeURIComponent(info.url)}`, {
          signal: AbortSignal.timeout(5000), redirect: 'error',
        });
        if (!response.ok) throw new Error('Preview unavailable');
        const raw = await response.text();
        if (raw.length > 100000) throw new Error('Preview too large');
        const data = JSON.parse(raw);
        const thumbnail = info.thumbnail || (typeof data.thumbnail_url === 'string' &&
          /^https:\/\/i\.vimeocdn\.com\//.test(data.thumbnail_url) ? data.thumbnail_url : null);
        return { ...info, thumbnail, title: String(data.title || info.provider).slice(0, 300), author: String(data.author_name || '').slice(0, 150) };
      })();
      pending.set(key, work);
      work.finally(() => pending.delete(key)).catch(() => {});
    }
    const value = await pending.get(key);
    if (cache.size >= 1000) cache.delete(cache.keys().next().value);
    cache.set(key, { value, expires: Date.now() + 3600000 });
    return res.json({ ...value, vertical: info.vertical });
  } catch {
    const value = { ...info, title: info.provider, author: '' };
    if (cache.size >= 1000) cache.delete(cache.keys().next().value);
    cache.set(key, { value, expires: Date.now() + 60000 });
    return res.json(value);
  }
});
module.exports = router;
