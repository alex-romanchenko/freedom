import { useEffect, useRef, useState } from 'react';
import { searchUsersApi } from '../api/usersApi';
import {
  followUserApi,
  unfollowUserApi,
  getFriendsApi,
  getUserFriendsApi,
  getIncomingRequestsApi,
  markRequestsSeenApi,
  ignoreFollowRequestApi,
} from '../api/followApi';
import { getFileUrl } from '../api/fileUrl';
import { t } from '../utils/i18n';
import { getIdentityColors } from '../utils/identityColors';

function Friends({ username, onOpenChat, onOpenUser, onRequestsSeen, requestSignal, language }) {
  const [activeTab, setActiveTab] = useState('friends');
  const [query, setQuery] = useState('');
  const [friends, setFriends] = useState([]);
  const [myFriends, setMyFriends] = useState([]);
  const [friendsStatus, setFriendsStatus] = useState('loading');
  const friendsRequestRef = useRef(0);
  const currentUser = JSON.parse(localStorage.getItem('user') || 'null');
  const [searchResults, setSearchResults] = useState([]);
  const [searchStatus, setSearchStatus] = useState('');
  const searchRequestRef = useRef(0);
  const [incomingRequests, setIncomingRequests] = useState([]);

  const loadFriends = async () => {
    const requestId = ++friendsRequestRef.current;
    setFriendsStatus('loading');
    try {
      const [data, own] = username
        ? await Promise.all([getUserFriendsApi(username), getFriendsApi()])
        : await getFriendsApi().then(data => [data, data]);
      if (requestId !== friendsRequestRef.current) return;
      setFriends(data);
      setMyFriends(own);
      setFriendsStatus('done');
    } catch (error) {
      if (requestId !== friendsRequestRef.current) return;
      console.error('Load friends failed:', error);
      setFriendsStatus('error');
    }
  };
  const ownFriendIds = new Set(myFriends.map(user => String(user.id)));
  const mutualFriends = friends.filter(user => ownFriendIds.has(String(user.id)));
  const listedFriends = activeTab === 'mutual' ? mutualFriends : friends;

  const loadIncomingRequests = async () => {
    const data = await getIncomingRequestsApi();
    setIncomingRequests(data);
  };

  

useEffect(() => {
  setActiveTab('friends');
  setFriends([]);
  setMyFriends([]);
  setQuery('');
  setSearchResults([]);
  setSearchStatus('');
  searchRequestRef.current += 1;
  loadFriends();
  return () => { friendsRequestRef.current += 1; };
}, [username]);

useEffect(() => {
  if (!username) {
    loadIncomingRequests();
  }
}, [username]);
  
  useEffect(() => {
  if (requestSignal > 0) {
    loadIncomingRequests();
  }
}, [requestSignal]);

  const requestsBadgeCount = incomingRequests.filter(
    (request) => request.seen_by_following === false
  ).length;

  const openRequestsTab = async () => {
    setActiveTab('requests');

    if (requestsBadgeCount > 0) {
      await markRequestsSeenApi();

      setIncomingRequests((prev) =>
        prev.map((user) => ({
          ...user,
          seen_by_following: true,
        }))
      );
      onRequestsSeen && onRequestsSeen();
    }
  };

  const searchUsers = async () => {
    if (!query.trim()) return;
    const requestId = ++searchRequestRef.current;
    setSearchResults([]);
    setSearchStatus('loading');
    try {
      const data = await searchUsersApi(query.trim());
      if (requestId !== searchRequestRef.current) return;
      setSearchResults(data);
      setSearchStatus('done');
    } catch (error) {
      if (requestId !== searchRequestRef.current) return;
      console.error('User search failed:', error);
      setSearchStatus('error');
    }
  };

  const addFriend = async (user) => {
    await followUserApi(user.id);

    setSearchResults((prev) =>
      prev.map((u) =>
        u.id === user.id ? { ...u, is_following: true } : u
      )
    );

    setIncomingRequests((prev) =>
      prev.filter((u) => u.id !== user.id)
    );

    loadFriends();
    loadIncomingRequests();
  };

  const removeFriend = async (userId) => {
    await unfollowUserApi(userId);

    if (!username) setFriends((prev) => prev.filter((u) => u.id !== userId));
    setMyFriends((prev) => prev.filter((u) => u.id !== userId));

    setSearchResults((prev) =>
      prev.map((u) =>
        u.id === userId ? { ...u, is_following: false } : u
      )
    );

    loadIncomingRequests();
  };

  const ignoreRequest = async (userId) => {
    await ignoreFollowRequestApi(userId);

    setIncomingRequests((prev) => prev.filter((u) => u.id !== userId));
  };

  const renderAvatar = (user) => {
    if (user.avatar) {
      return (
        <img
          className="friend-avatar"
          src={getFileUrl(user.avatar)}
          alt=""
          onClick={() => onOpenUser(user.username)}
          style={{ cursor: 'pointer' }}
        />
      );
    }

    const colors = getIdentityColors(user.username || user.id);

    return (
      <div
        className="friend-avatar friend-placeholder"
        onClick={() => onOpenUser(user.username)}
        style={{
          cursor: 'pointer',
          backgroundColor: colors.background,
          color: colors.foreground,
        }}
      >
        {user.display_name?.[0] || '?'}
      </div>
    );
  };

  const renderUserCard = (user, isFriendList = false, isRequest = false) => (
    <div key={user.id} className="friend-card">
      {renderAvatar(user)}

      <div
        className="friend-info"
        onClick={() => onOpenUser(user.username)}
        style={{ cursor: 'pointer' }}
      >
        <strong>{user.display_name}</strong>
        <p className="username">@{user.username}</p>
      </div>

      {String(user.id) !== String(currentUser?.id) && <div className="friend-actions">
        {isRequest ? (
          <>
            <button
              className="secondary-btn"
              onClick={() => addFriend(user)}
            >
              {t('add', language)}
            </button>
            <button
              className="secondary-btn"
              onClick={() => ignoreRequest(user.id)}
            >
              {t('ignore', language)}
            </button>
          </>
        ) : isFriendList || user.is_following ? (
          <button className="secondary-btn" onClick={() => removeFriend(user.id)}>
            {t('remove', language)}
          </button>
        ) : (
          <button className="secondary-btn" onClick={() => addFriend(user)}>
            {t('add', language)}
          </button>
        )}
      </div>}
    </div>
  );

  return (
    <div className="page content-inset-page">
      <div className="feed-tabs friends-tabs">
        <button
          className={activeTab === 'friends' ? 'active' : ''}
          onClick={() => setActiveTab('friends')}
        >
          {t('friends', language)}
        </button>

        {!username && <button
          className={activeTab === 'requests' ? 'active' : ''}
          onClick={openRequestsTab}
        >
          {t('friends_requests_tab', language)}
          {requestsBadgeCount > 0 && (
            <span className="friend-request-badge">
              {requestsBadgeCount}
            </span>
          )}
        </button>}
        {username && <button className={activeTab === 'mutual' ? 'active' : ''} onClick={() => setActiveTab('mutual')}>
          {t('mutual_friends', language)}
        </button>}
      </div>

      {(activeTab === 'friends' || (username && activeTab === 'mutual')) && (
        <>
          {!username && <>
          <h3>{t('find_new_friends', language)}</h3>

          <div className="friends-search">
            <input
              value={query}
              onChange={(e) => {
                setQuery(e.target.value);
                searchRequestRef.current += 1;
                setSearchStatus('');
                setSearchResults([]);
              }}
              onKeyDown={(e) => {
                if (e.key === 'Enter') {
                  searchUsers();
                }
              }}
              placeholder={t('find_user_placeholder', language)}
            />

            <button className="primary-btn" onClick={searchUsers}>
              {t('search', language)}
            </button>
          </div>

          <div className="friends-list">
            <div role="status" aria-live="polite">
              {searchStatus === 'loading' && <p className="username">{t('loading', language)}</p>}
              {searchStatus === 'done' && searchResults.length === 0 && <p className="username">{t('no_users_found', language)}</p>}
              {searchStatus === 'error' && <p className="username">{t('user_search_error', language)}</p>}
            </div>
            {searchResults.map((user) => renderUserCard(user))}
          </div>

          <hr />
          </>}

          <h3>{username
            ? activeTab === 'mutual' ? t('mutual_friends', language) : t('friends_of_user', language).replace('{username}', username)
            : t('your_friends', language)}</h3>

          <div className="friends-list">
            {friendsStatus === 'loading' && <p className="username">{t('loading', language)}</p>}
            {friendsStatus === 'error' && <p className="username">{t('friends_load_error', language)}</p>}
            {friendsStatus === 'done' && listedFriends.length === 0 && (
              <p className="username">{t(activeTab === 'mutual' ? 'no_mutual_friends' : 'no_friends', language)}</p>
            )}

            {friendsStatus === 'done' && listedFriends.map((user) => renderUserCard({ ...user, is_following: ownFriendIds.has(String(user.id)) }, !username))}
          </div>
        </>
      )}

      {!username && activeTab === 'requests' && (
        <>
          <h3>{t('friend_requests', language)}</h3>

          <div className="friends-list">
            {incomingRequests.length === 0 && (
              <p className="username">{t('no_friend_requests', language)}</p>
            )}

            {incomingRequests.map((user) =>
              renderUserCard(user, false, true)
            )}
          </div>
        </>
      )}
    </div>
  );
}

export default Friends;
