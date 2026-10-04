import { useEffect, useState } from 'react';
import { IoClose, IoTrashOutline, IoSend } from 'react-icons/io5';

export default function PhotoSendModal({ files, caption, onCaption, onFiles, onClose, onSend, language }) {
  const [urls, setUrls] = useState([]);
  const [sending, setSending] = useState(false);
  const [error, setError] = useState('');
  useEffect(() => {
    const next = files.map((file) => URL.createObjectURL(file));
    setUrls(next);
    return () => next.forEach((url) => URL.revokeObjectURL(url));
  }, [files]);
  useEffect(() => {
    const escape = (event) => { if (event.key === 'Escape' && !sending) onClose(); };
    document.addEventListener('keydown', escape);
    return () => document.removeEventListener('keydown', escape);
  }, [sending, onClose]);
  return <div className="photo-send-overlay" onClick={() => !sending && onClose()}>
    <section className="photo-send-modal" role="dialog" aria-modal="true" aria-label="Send photos" onClick={(event) => event.stopPropagation()}>
      <header><button disabled={sending} onClick={onClose}><IoClose /></button><strong>{language === 'uk' ? 'Надіслати фото' : language === 'ru' ? 'Отправить фото' : 'Send photos'}{files.length > 1 ? ` (${files.length})` : ''}</strong></header>
      <div className={`photo-send-grid ${files.length === 1 ? 'single' : ''}`}>
        {urls.map((url, index) => <div className="photo-send-tile" key={url}>
          <img src={url} alt="" />
          <button disabled={sending} className="photo-send-remove" aria-label="Remove photo" onClick={() => {
            const remaining = files.filter((_, itemIndex) => index !== itemIndex);
            if (remaining.length) onFiles(remaining); else onClose();
          }}><IoTrashOutline /></button>
        </div>)}
      </div>
      {error && <p role="alert">{error}</p>}
      <form onSubmit={async (event) => {
        event.preventDefault(); setSending(true); setError('');
        try { await onSend(); } catch { setError(language === 'uk' ? 'Не вдалося надіслати. Спробуйте ще раз.' : 'Could not send. Please retry.'); } finally { setSending(false); }
      }}>
        <input autoFocus disabled={sending} value={caption} onChange={(event) => onCaption(event.target.value)} placeholder={language === 'uk' ? 'Додати підпис…' : 'Add a caption…'} />
        <button className="primary-btn" disabled={sending} aria-label="Send">{sending ? '…' : <IoSend />}</button>
      </form>
    </section>
  </div>;
}
