import { useEffect, useRef, useState } from 'react';
import { getFileUrl } from '../../api/fileUrl';

function StaticGif({ src }) {
  const canvasRef = useRef(null);
  return <span className="chat-static-gif">
    <canvas ref={canvasRef} width={64} height={64} />
    <img src={src} alt="" onLoad={(event) => {
      const image = event.currentTarget;
      const canvas = canvasRef.current;
      if (!canvas) return;
      const scale = Math.max(64 / image.naturalWidth, 64 / image.naturalHeight);
      const width = image.naturalWidth * scale;
      const height = image.naturalHeight * scale;
      canvas.getContext('2d').drawImage(image, (64 - width) / 2, (64 - height) / 2, width, height);
    }} />
  </span>;
}

function DeferredMediaPreview({ src, gif }) {
  const ref = useRef(null);
  const [visible, setVisible] = useState(false);

  useEffect(() => {
    const observer = new IntersectionObserver(([entry]) => {
      if (entry.isIntersecting) {
        observer.disconnect();
        setVisible(true);
      }
    });
    observer.observe(ref.current);
    return () => observer.disconnect();
  }, []);

  return <span ref={ref} className="chat-deferred-preview">
    {visible && (gif ? <StaticGif src={src} /> : <video src={src} muted playsInline preload="metadata" />)}
  </span>;
}

export default function ChatMediaPreview({ conversation }) {
  const items = conversation.last_message_media_previews?.length
    ? conversation.last_message_media_previews.slice(-3)
    : conversation.last_message_video ? [{ type: 'video', path: conversation.last_message_video }]
      : conversation.last_message_image ? [{ type: 'image', path: conversation.last_message_image }] : [];
  return <span className="chat-media-previews">{items.map((item, index) => {
    const src = getFileUrl(item.path);
    const gif = item.type === 'gif' || /\.gif(?:\?|$)/i.test(item.path);
    return <span key={`${item.path}-${index}`} className="chat-media-thumbnail">
      {gif || item.type === 'video'
        ? <DeferredMediaPreview src={src} gif={gif} />
        : <img src={src} alt="" loading="lazy" decoding="async" />}
      {gif && <small>GIF</small>}{item.type === 'video' && <small>▶</small>}
    </span>;
  })}</span>;
}
