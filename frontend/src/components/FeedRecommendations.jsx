import { useCallback, useEffect, useRef, useState } from 'react';
import { IoChevronBack, IoChevronForward, IoClose } from 'react-icons/io5';
import FollowButton from './FollowButton';
import { getFileUrl } from '../api/fileUrl';
import { getIdentityColors } from '../utils/identityColors';
import { t } from '../utils/i18n';

function FeedRecommendations({
  users,
  language,
  placement,
  onOpenUser,
  onDismiss,
  onFollowed,
}) {
  const scrollRef = useRef(null);
  const [canScrollLeft, setCanScrollLeft] = useState(false);
  const [canScrollRight, setCanScrollRight] = useState(false);

  const updateScrollButtons = useCallback(() => {
    const element = scrollRef.current;
    if (!element) return;
    const edgeTolerance = 2;
    setCanScrollLeft(element.scrollLeft > edgeTolerance);
    setCanScrollRight(
      element.scrollLeft + element.clientWidth <
        element.scrollWidth - edgeTolerance,
    );
  }, []);

  useEffect(() => {
    const element = scrollRef.current;
    if (!element) return undefined;

    const frame = window.requestAnimationFrame(updateScrollButtons);
    element.addEventListener('scroll', updateScrollButtons, { passive: true });
    window.addEventListener('resize', updateScrollButtons);
    const resizeObserver = typeof ResizeObserver === 'undefined'
      ? null
      : new ResizeObserver(updateScrollButtons);
    resizeObserver?.observe(element);

    return () => {
      window.cancelAnimationFrame(frame);
      element.removeEventListener('scroll', updateScrollButtons);
      window.removeEventListener('resize', updateScrollButtons);
      resizeObserver?.disconnect();
    };
  }, [users.length, placement, updateScrollButtons]);

  const scrollRecommendations = (direction) => {
    const element = scrollRef.current;
    if (!element) return;
    const distance = Math.max(240, element.clientWidth - 72);
    element.scrollBy({ left: direction * distance, behavior: 'smooth' });
  };

  if (!users.length) return null;

  return (
    <section className="feed-recommendations" aria-label={t('suggested_for_you', language)}>
      <h3>{t('suggested_for_you', language)}</h3>
      <div className="feed-recommendations-track">
        {canScrollLeft && (
          <button
            type="button"
            className="feed-recommendations-arrow feed-recommendations-arrow-left"
            aria-label={t('scroll_recommendations_left', language)}
            onClick={() => scrollRecommendations(-1)}
          >
            <IoChevronBack />
          </button>
        )}
        <div ref={scrollRef} className="feed-recommendations-scroll">
          {users.map((user) => {
            const colors = getIdentityColors(user.username || user.id);
            const name = user.display_name || user.username;
            const mutualCount = Number(user.mutual_friends_count || 0);
            const mutualFriends = Array.isArray(user.mutual_friends)
              ? user.mutual_friends.slice(0, 3)
              : [];

            return (
              <article className="feed-recommendation-card" key={`${placement}-${user.id}`}>
                <button
                  type="button"
                  className="feed-recommendation-close"
                  aria-label={t('hide_recommendation', language)}
                  onClick={() => onDismiss(user)}
                >
                  <IoClose />
                </button>
                <button
                  type="button"
                  className="feed-recommendation-profile"
                  onClick={() => onOpenUser(user.username)}
                >
                  {user.avatar ? (
                    <img src={getFileUrl(user.avatar)} alt="" />
                  ) : (
                    <span
                      className="feed-recommendation-avatar"
                      style={{
                        backgroundColor: colors.background,
                        color: colors.foreground,
                      }}
                    >
                      {name?.[0] || '?'}
                    </span>
                  )}
                  <strong title={name}>{name}</strong>
                  <span className="feed-recommendation-reason">
                    {mutualCount > 0 ? (
                      <>
                        {mutualFriends.length > 0 && (
                          <span className="feed-mutual-avatars" aria-hidden="true">
                            {mutualFriends.map((friend) => {
                              const friendName = friend.display_name || friend.username || '?';
                              const friendColors = getIdentityColors(friend.username || friend.id);
                              return friend.avatar ? (
                                <img
                                  key={friend.id}
                                  src={getFileUrl(friend.avatar)}
                                  alt=""
                                />
                              ) : (
                                <span
                                  key={friend.id}
                                  className="feed-mutual-avatar-placeholder"
                                  style={{
                                    backgroundColor: friendColors.background,
                                    color: friendColors.foreground,
                                  }}
                                >
                                  {friendName[0]}
                                </span>
                              );
                            })}
                          </span>
                        )}
                        <span>
                          {t('mutual_friends_count', language, { count: mutualCount })}
                        </span>
                      </>
                    ) : (
                      `@${user.username || ''}`
                    )}
                  </span>
                </button>
                <FollowButton
                  userId={user.id}
                  initialIsFollowing={false}
                  language={language}
                  onChanged={(following) => following && onFollowed(user)}
                />
              </article>
            );
          })}
        </div>
        {canScrollRight && (
          <button
            type="button"
            className="feed-recommendations-arrow feed-recommendations-arrow-right"
            aria-label={t('scroll_recommendations_right', language)}
            onClick={() => scrollRecommendations(1)}
          >
            <IoChevronForward />
          </button>
        )}
      </div>
    </section>
  );
}

export default FeedRecommendations;
