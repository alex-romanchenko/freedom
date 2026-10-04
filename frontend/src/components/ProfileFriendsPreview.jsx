import { useEffect, useRef, useState } from 'react';
import { getFileUrl } from '../api/fileUrl';
import { getIdentityColors } from '../utils/identityColors';
import { t } from '../utils/i18n';

export default function ProfileFriendsPreview({ friends, onOpenUser, language }) {
  const containerRef = useRef(null);
  const [visibleCount, setVisibleCount] = useState(1);

  useEffect(() => {
    const container = containerRef.current;
    const updateCount = () => {
      // Match the item width and gap in profile.css; only show complete items.
      setVisibleCount(Math.max(1, Math.floor((container.clientWidth + 18) / 90)));
    };
    updateCount();
    const observer = new ResizeObserver(updateCount);
    observer.observe(container);
    return () => observer.disconnect();
  }, []);

  return (
    <div className="profile-friends-preview" ref={containerRef}>
      {friends.length === 0 && <p className="username">{t('no_friends', language)}</p>}
      {friends.slice(0, visibleCount).map((friend) => {
        const colors = getIdentityColors(friend.username || friend.id);
        const name = friend.display_name || friend.displayName || friend.username || '?';
        return (
          <div key={friend.id} className="profile-friend" onClick={() => onOpenUser(friend.username)}>
            {friend.avatar ? (
              <img src={getFileUrl(friend.avatar)} alt="" />
            ) : (
              <div className="profile-friend-placeholder" style={{ backgroundColor: colors.background, color: colors.foreground }}>
                {name[0]}
              </div>
            )}
            <span title={name}>{name}</span>
          </div>
        );
      })}
    </div>
  );
}
