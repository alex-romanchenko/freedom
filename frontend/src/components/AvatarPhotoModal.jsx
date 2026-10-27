import { useEffect, useState } from 'react';
import api from '../api/api';
import PhotoModal from './PhotoModal';
import { t } from '../utils/i18n';

export default function AvatarPhotoModal({ userId, language, onClose, onPhotoChanged }) {
  const [photo, setPhoto] = useState(null);
  const [error, setError] = useState(false);

  useEffect(() => {
    const controller = new AbortController();
    setPhoto(null);
    setError(false);
    api.get(`/photos/user/${userId}/avatar`, { signal: controller.signal })
      .then(({ data }) => {
        if (!controller.signal.aborted) {
          if (data?.id) setPhoto(data);
          else setError(true);
        }
      })
      .catch(() => {
        if (!controller.signal.aborted) setError(true);
      });
    return () => controller.abort();
  }, [userId]);

  if (photo) {
    return <PhotoModal photo={photo} language={language} onClose={onClose} onPhotoChanged={onPhotoChanged} />;
  }

  return <div className="photo-modal-overlay" role="dialog" aria-modal="true">
    <button type="button" className="photo-modal-close" onClick={onClose} aria-label={t('cancel', language)}>×</button>
    <p role="status" style={{ color: 'white' }}>{error
      ? language === 'uk' ? 'Не вдалося завантажити аватарку. Спробуйте відкрити її ще раз.' : 'Could not load avatar. Please close and try again.'
      : t('loading', language)}</p>
  </div>;
}
