import { useEffect, useId, useRef, useState } from 'react';
import { IoClose, IoSearch } from 'react-icons/io5';
import { getFileUrl } from '../api/fileUrl';
import { getPostLikesApi } from '../api/postsApi';
import { getIdentityAvatarStyle } from '../utils/identityColors';
import { t } from '../utils/i18n';
import FollowButton from './FollowButton';

const PAGE_SIZE = 20;

function LikesResults({ postId, search, language, currentUserId, onUserClick }) {
  const [users, setUsers] = useState([]);
  const [request, setRequest] = useState({ offset: 0 });
  const [status, setStatus] = useState('loading');
  const [hasMore, setHasMore] = useState(false);

  useEffect(() => {
    const controller = new AbortController();
    const timer = window.setTimeout(async () => {
      try {
        const page = await getPostLikesApi(postId, {
          search, limit: PAGE_SIZE, offset: request.offset, signal: controller.signal,
        });
        if (controller.signal.aborted) return;
        setUsers((previous) => {
          const ids = new Set(previous.map((user) => user.id));
          return [...previous, ...page.filter((user) => !ids.has(user.id))];
        });
        setHasMore(page.length === PAGE_SIZE);
        setStatus('ready');
      } catch {
        if (!controller.signal.aborted) setStatus('error');
      }
    }, search && request.offset === 0 ? 300 : 0);

    return () => {
      window.clearTimeout(timer);
      controller.abort();
    };
  }, [postId, search, request]);

  function load(offset) {
    setStatus('loading');
    setRequest({ offset });
  }

  return (
    <div className="post-likes-results" aria-busy={status === 'loading'}>
      {users.length > 0 && (
        <ul>
          {users.map((user) => (
            <li className="post-likes-row" key={user.id}>
              <button type="button" className="post-likes-profile" onClick={() => onUserClick(user.username)}>
                {user.avatar ? (
                  <img className="likes-avatar" src={getFileUrl(user.avatar)} alt="" />
                ) : (
                  <span className="likes-avatar" style={getIdentityAvatarStyle(user.username || user.id)}>
                    {(user.display_name || user.username || '?')[0].toUpperCase()}
                  </span>
                )}
                <span className="post-likes-identity">
                  <strong>{user.display_name || user.username}</strong>
                  <span>@{user.username}</span>
                </span>
              </button>
              {currentUserId != null && String(user.id) !== String(currentUserId) && (
                <FollowButton userId={user.id} initialIsFollowing={user.is_following} language={language} />
              )}
            </li>
          ))}
        </ul>
      )}
      {status === 'loading' && <p role="status">{t('loading', language)}</p>}
      {status === 'error' && (
        <div>
          <p role="alert">{t('likes_load_error', language)}</p>
          <button type="button" className="secondary-btn" onClick={() => load(request.offset)}>
            {t('likes_retry', language)}
          </button>
        </div>
      )}
      {status === 'ready' && users.length === 0 && (
        <p role="status">{t(search ? 'no_users_found' : 'no_likes', language)}</p>
      )}
      {status === 'ready' && hasMore && (
        <button type="button" className="secondary-btn" onClick={() => load(request.offset + PAGE_SIZE)}>
          {t('likes_load_more', language)}
        </button>
      )}
    </div>
  );
}

export default function PostLikesDialog({ postId, language, onClose, onUserClick }) {
  const dialog = useRef(null);
  const titleId = useId();
  const [query, setQuery] = useState('');
  const search = query.trim().replace(/^@/, '');
  const currentUserId = JSON.parse(localStorage.getItem('user'))?.id;

  useEffect(() => {
    const element = dialog.current;
    element.showModal();
    return () => element.close();
  }, []);

  return (
    <dialog
      ref={dialog}
      className="post-likes-dialog"
      aria-labelledby={titleId}
      onCancel={(event) => {
        event.preventDefault();
        onClose();
      }}
    >
      <header>
        <h2 id={titleId}>{t('liked_by', language)}</h2>
        <button type="button" className="post-inline-action" aria-label={t('close', language)} onClick={onClose}>
          <IoClose aria-hidden="true" />
        </button>
      </header>
      <label className="post-likes-search">
        <IoSearch aria-hidden="true" />
        <input
          type="search"
          maxLength={80}
          aria-label={t('search', language)}
          placeholder={t('search', language)}
          value={query}
          onChange={(event) => setQuery(event.target.value)}
        />
      </label>
      <LikesResults
        key={JSON.stringify([postId, search])}
        postId={postId}
        search={search}
        language={language}
        currentUserId={currentUserId}
        onUserClick={(username) => {
          onClose();
          onUserClick?.(username);
        }}
      />
    </dialog>
  );
}
