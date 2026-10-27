function parseVideoLink(value) {
  try {
    const url = new URL(value);
    if (!['http:', 'https:'].includes(url.protocol) || url.username || url.password || url.port) return null;
    const host = url.hostname.toLowerCase().replace(/^www\./, '');
    let id;
    if (host === 'youtu.be') id = url.pathname.slice(1).split('/')[0];
    if (['youtube.com', 'm.youtube.com', 'music.youtube.com'].includes(host)) {
      id = url.pathname === '/watch' ? url.searchParams.get('v') : url.pathname.match(/^\/(?:shorts|embed|live)\/([^/]+)/)?.[1];
    }
    if (id && /^[\w-]{11}$/.test(id)) return {
      provider: 'YouTube', id, url: `https://www.youtube.com/watch?v=${id}`,
      embedUrl: `https://www.youtube.com/embed/${id}`,
      thumbnail: `https://i.ytimg.com/vi/${id}/hqdefault.jpg`,
      vertical: url.pathname.startsWith('/shorts/'),
    };
    if (host === 'vimeo.com' && /^\/\d+\/?$/.test(url.pathname)) {
      id = url.pathname.split('/')[1];
      return { provider: 'Vimeo', id, url: `https://vimeo.com/${id}`, embedUrl: `https://player.vimeo.com/video/${id}`, vertical: false };
    }
  } catch {}
  return null;
}
module.exports = { parseVideoLink };
