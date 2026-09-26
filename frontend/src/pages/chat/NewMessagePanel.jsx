import { useEffect, useMemo, useState } from 'react';
import {
  IoArrowBack,
  IoChatbubbleEllipses,
  IoChevronForward,
  IoPeople,
  IoSearch,
} from 'react-icons/io5';
import api from '../../api/api';
import { getFileUrl } from '../../api/fileUrl';
import { t } from '../../utils/i18n';
import { getIdentityColors } from '../../utils/identityColors';

function formatActivity(friend, language, online) {
  if (online) return t('online', language);
  if (!friend.last_seen) return `@${friend.username || ''}`;

  const lastSeen = new Date(friend.last_seen);
  if (Number.isNaN(lastSeen.getTime())) return `@${friend.username || ''}`;

  const now = new Date();
  const sameDay =
    now.getFullYear() === lastSeen.getFullYear() &&
    now.getMonth() === lastSeen.getMonth() &&
    now.getDate() === lastSeen.getDate();
  const time = sameDay
    ? lastSeen.toLocaleTimeString(language, {
        hour: '2-digit',
        minute: '2-digit',
      })
    : lastSeen.toLocaleDateString(language);

  return t('activity_at', language).replace('{time}', time);
}

function NewMessagePanel({
  language,
  onlineUsers,
  onBack,
  onCreateGroup,
  onSelectFriend,
}) {
  const [friends, setFriends] = useState([]);
  const [query, setQuery] = useState('');
  const [loading, setLoading] = useState(true);
  const [openingId, setOpeningId] = useState(null);
  const [error, setError] = useState('');

  useEffect(() => {
    let active = true;

    api
      .get('/follow')
      .then((response) => {
        if (active) setFriends(response.data || []);
      })
      .catch(() => {
        if (active) setError(t('no_friends', language));
      })
      .finally(() => {
        if (active) setLoading(false);
      });

    return () => {
      active = false;
    };
  }, [language]);

  const visibleFriends = useMemo(() => {
    const normalized = query.trim().toLowerCase();
    return friends
      .filter((friend) => {
        if (!normalized) return true;
        return `${friend.display_name || ''} ${friend.username || ''}`
          .toLowerCase()
          .includes(normalized);
      })
      .sort((left, right) => {
        const leftOnline = onlineUsers.includes(String(left.id));
        const rightOnline = onlineUsers.includes(String(right.id));
        if (leftOnline !== rightOnline) return leftOnline ? -1 : 1;

        const leftTime = new Date(left.last_seen || 0).getTime();
        const rightTime = new Date(right.last_seen || 0).getTime();
        if (leftTime !== rightTime) return rightTime - leftTime;

        return String(left.display_name || left.username || '').localeCompare(
          String(right.display_name || right.username || ''),
          language
        );
      });
  }, [friends, language, onlineUsers, query]);

  const openFriend = async (friend) => {
    if (openingId !== null) return;
    setOpeningId(friend.id);
    setError('');
    try {
      await onSelectFriend(friend);
    } catch {
      setError(t('open_chat_failed', language));
      setOpeningId(null);
    }
  };

  return (
    <section className="new-message-panel">
      <header className="new-message-header">
        <button type="button" onClick={onBack} aria-label="Back">
          <IoArrowBack />
        </button>
        <h2>{t('new_message', language)}</h2>
        <IoChatbubbleEllipses aria-hidden="true" />
      </header>

      <label className="new-message-search">
        <IoSearch />
        <input
          value={query}
          onChange={(event) => setQuery(event.target.value)}
          placeholder={t('search_friends', language)}
        />
      </label>

      <button
        type="button"
        className="new-message-group-button"
        onClick={onCreateGroup}
      >
        <span className="new-message-group-icon">
          <IoPeople />
        </span>
        <strong>{t('new_group', language)}</strong>
        <IoChevronForward />
      </button>

      <h3 className="new-message-sort-title">
        {t('activity_sorting', language)}
      </h3>

      {loading ? (
        <div className="new-message-state">…</div>
      ) : error ? (
        <div className="new-message-state">{error}</div>
      ) : visibleFriends.length === 0 ? (
        <div className="new-message-state">{t('no_friends', language)}</div>
      ) : (
        <div className="new-message-friends custom-scroll">
          {visibleFriends.map((friend) => {
            const online = onlineUsers.includes(String(friend.id));
            const colors = getIdentityColors(friend.username || friend.id);
            const name = friend.display_name || friend.username || '?';

            return (
              <button
                type="button"
                className="new-message-friend"
                key={friend.id}
                onClick={() => openFriend(friend)}
                disabled={openingId !== null}
              >
                <span className="new-message-avatar-wrap">
                  {friend.avatar ? (
                    <img src={getFileUrl(friend.avatar)} alt="" />
                  ) : (
                    <span
                      className="new-message-avatar-placeholder"
                      style={{
                        backgroundColor: colors.background,
                        color: colors.foreground,
                      }}
                    >
                      {name[0]?.toUpperCase()}
                    </span>
                  )}
                  {online && <span className="new-message-online-dot" />}
                </span>
                <span className="new-message-friend-copy">
                  <strong>{name}</strong>
                  <small className={online ? 'online' : ''}>
                    {formatActivity(friend, language, online)}
                  </small>
                </span>
                {openingId === friend.id && (
                  <span className="new-message-opening">…</span>
                )}
              </button>
            );
          })}
        </div>
      )}
    </section>
  );
}

export default NewMessagePanel;
