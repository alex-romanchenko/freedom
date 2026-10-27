import { useEffect, useState } from 'react';
import api from '../../api/api';
import { firstVideoLink } from '../../utils/videoLinks';

const requests = new Map();
export default function useVideoLinkPreview(text, delay = 0) {
  const url = firstVideoLink(text);
  const [result, setResult] = useState(null);
  useEffect(() => {
    let active = true;
    if (!url) return;
    const timer = setTimeout(() => {
      const cached = requests.get(url);
      if (!cached || cached.expires < Date.now()) {
        if (requests.size >= 200) requests.delete(requests.keys().next().value);
        const promise = api.get('/link-preview', { params: { url } }).then(({ data }) => data);
        requests.set(url, { promise, expires: Date.now() + 300000 });
        promise.catch(() => requests.delete(url));
      }
      requests.get(url).promise.then(preview => {
        if (active) setResult({ url, preview });
      }).catch(() => {});
    }, delay);
    return () => { active = false; clearTimeout(timer); };
  }, [url, delay]);
  return { url, preview: result?.url === url ? result.preview : null };
}
