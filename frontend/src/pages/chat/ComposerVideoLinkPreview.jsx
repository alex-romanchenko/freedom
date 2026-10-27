import useVideoLinkPreview from './useVideoLinkPreview';

export default function ComposerVideoLinkPreview({ text }) {
  const { preview } = useVideoLinkPreview(text, 350);
  if (!preview) return null;
  return <div className="composer-video-link" role="status">
    {preview.thumbnail && <img src={preview.thumbnail} alt="" referrerPolicy="no-referrer" />}
    <div><strong>{preview.provider}</strong><span>{preview.title}</span></div>
  </div>;
}
