import { useRef } from 'react';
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

export default function ChatMediaPreview({ conversation }) {
  const items = conversation.last_message_media_previews?.length
    ? conversation.last_message_media_previews.slice(-3)
    : conversation.last_message_video ? [{ type: 'video', path: conversation.last_message_video }]
      : conversation.last_message_image ? [{ type: 'image', path: conversation.last_message_image }] : [];
  return <span className="chat-media-previews">{items.map((item, index) => {
    const src = getFileUrl(item.path);
    const gif = item.type === 'gif' || /\.gif(?:\?|$)/i.test(item.path);
    return <span key={`${item.path}-${index}`} className="chat-media-thumbnail">
      {gif ? <StaticGif src={src} /> : item.type === 'video'
        ? <video src={src} muted playsInline preload="metadata" /> : <img src={src} alt="" loading="lazy" />}
      {gif && <small>GIF</small>}{item.type === 'video' && <small>▶</small>}
    </span>;
  })}</span>;
}
