export function firstVideoLink(text) {
  for (const match of String(text || '').matchAll(/https?:\/\/[^\s<>]+/gi)) {
    try {
      const value = match[0].replace(/[.,!?)\]}]+$/, '');
      const url = new URL(value);
      if (url.username || url.password || url.port) continue;
      const host = url.hostname.toLowerCase().replace(/^www\./, '');
      let id;
      if (host === 'youtu.be') id = url.pathname.slice(1).split('/')[0];
      if (['youtube.com', 'm.youtube.com', 'music.youtube.com'].includes(host)) {
        id = url.pathname === '/watch' ? url.searchParams.get('v')
          : url.pathname.match(/^\/(?:shorts|embed|live)\/([^/]+)/)?.[1];
      }
      if (id && /^[\w-]{11}$/.test(id)) return value;
      if (host === 'vimeo.com' && /^\/\d+\/?$/.test(url.pathname)) return value;
    } catch {}
  }
  return '';
}

export function isShortVideoLink(url) {
  try { return new URL(url).pathname.startsWith('/shorts/'); } catch { return false; }
}
