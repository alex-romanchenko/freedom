import { useState } from 'react';
import { getFileUrl } from '../../api/fileUrl';

export default function MessageVideo({ src, onOpen }) {
  const [remaining, setRemaining] = useState(null);
  const updateTime = (event) => {
    const video = event.currentTarget;
    if (Number.isFinite(video.duration)) setRemaining(Math.max(0, Math.ceil(video.duration - video.currentTime)));
  };
  const minutes = remaining === null ? null : Math.floor(remaining / 60);
  return <div className="message-video-wrap" onClick={onOpen}>
    <video className="message-video" src={getFileUrl(src)} autoPlay muted loop playsInline onLoadedMetadata={updateTime} onTimeUpdate={updateTime} />
    {remaining !== null && <span className="message-video-remaining">{minutes}:{String(remaining % 60).padStart(2, '0')}</span>}
  </div>;
}
