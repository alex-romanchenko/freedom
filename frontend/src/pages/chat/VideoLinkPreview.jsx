import { useEffect, useState } from 'react';
import useVideoLinkPreview from './useVideoLinkPreview';

export default function VideoLinkPreview({ text, language }) {
  const { url, preview } = useVideoLinkPreview(text);
  const [playing, setPlaying] = useState(false);
  useEffect(() => {
    setPlaying(false);
  }, [url]);
  if (!preview) return null;
  const playLabel = language === 'uk' ? 'Відтворити відео' : language === 'ru' ? 'Воспроизвести видео' : 'Play video';
  return <div className={`video-link-preview ${preview.vertical ? 'vertical' : ''}`} onDoubleClick={e => e.stopPropagation()}>
    <a href={preview.url} target="_blank" rel="noopener noreferrer" className="video-link-heading">
      <small>{preview.provider}</small><strong>{preview.title}</strong>
      {preview.author && <span>{preview.author}</span>}
    </a>
    <div className="video-link-media">
    {playing ? <iframe title={preview.title} src={`${preview.embedUrl}?autoplay=1`} allow="autoplay; encrypted-media; fullscreen; picture-in-picture" allowFullScreen referrerPolicy="strict-origin-when-cross-origin" />
      : <button type="button" className="video-link-play" aria-label={playLabel} onClick={() => setPlaying(true)}>
        {preview.thumbnail && <img src={preview.thumbnail} loading="lazy" alt="" referrerPolicy="no-referrer" />}
        <span aria-hidden="true">▶</span>
      </button>}
    </div>
  </div>;
}
