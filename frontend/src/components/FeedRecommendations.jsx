import { IoClose } from 'react-icons/io5';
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
  if (!users.length) return null;

  return (
    <section className="feed-recommendations" aria-label={t('suggested_for_you', language)}>
      <h3>{t('suggested_for_you', language)}</h3>
      <div className="feed-recommendations-scroll">
        {users.map((user) => {
          const colors = getIdentityColors(user.username || user.id);
          const name = user.display_name || user.username;
          const mutualCount = Number(user.mutual_friends_count || 0);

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
                  {mutualCount > 0
                    ? t('mutual_friends_count', language, { count: mutualCount })
                    : `@${user.username || ''}`}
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
    </section>
  );
}

export default FeedRecommendations;
