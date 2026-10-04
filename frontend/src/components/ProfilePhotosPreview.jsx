import { useEffect, useRef, useState } from 'react';
import { getFileUrl } from '../api/fileUrl';
import { t } from '../utils/i18n';

export default function ProfilePhotosPreview({ photos, onSelectPhoto, language }) {
  const containerRef = useRef(null);
  const [visibleCount, setVisibleCount] = useState(1);

  useEffect(() => {
    const container = containerRef.current;
    const updateCount = () => {
      // Keep thumbnails at least 120px wide, with a 10px gap.
      setVisibleCount(Math.max(1, Math.floor((container.clientWidth + 10) / 130)));
    };
    updateCount();
    const observer = new ResizeObserver(updateCount);
    observer.observe(container);
    return () => observer.disconnect();
  }, []);

  const visiblePhotos = photos.slice(0, visibleCount);
  return (
    <div className="profile-photos-preview" ref={containerRef}
      style={{ gridTemplateColumns: `repeat(${Math.max(1, visiblePhotos.length)}, minmax(0, 1fr))` }}>
      {photos.length === 0 && <p className="username">{t('no_photos', language)}</p>}
      {visiblePhotos.map((photo) => (
        <button key={photo.id} type="button" className="profile-photo-preview" onClick={() => onSelectPhoto(photo)}>
          <img src={getFileUrl(photo.image)} alt={t('photos', language)} />
        </button>
      ))}
    </div>
  );
}
