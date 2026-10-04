import { useEffect, useState } from 'react';
import { getPopularPostsApi } from '../api/postsApi';
import { getFileUrl } from '../api/fileUrl';
import { getIdentityAvatarStyle } from '../utils/identityColors';
import { t } from '../utils/i18n';

function PopularPosts({ onOpenUser, language }) {
  const [posts, setPosts] = useState([]);

  useEffect(() => {
    async function load() {
      try {
        const data = await getPopularPostsApi();
        setPosts(data);
      } catch (err) {
        console.error(err);
      }
    }

    load();
  }, []);

  return (
    <div className="side-card">
      <h3>{t('popular_posts', language)}</h3>

      {posts.map((post) => (
        <div key={post.id} className="popular-post">
          <div
            className="popular-post-user"
            onClick={() => onOpenUser(post.username)}
          >
            {post.avatar ? (
              <img src={getFileUrl(post.avatar)} alt="" />
            ) : (
              <div className="popular-post-avatar" style={getIdentityAvatarStyle(post.username || post.user_id)}>
                {post.display_name?.[0] || '?'}
              </div>
            )}

            <strong>{post.display_name}</strong>
          </div>

          <p>{post.text}</p>

          {post.image && (
            <img
              className="popular-post-image"
              src={getFileUrl(post.image)}
              alt=""
            />
          )}
        </div>
      ))}
    </div>
  );
}

export default PopularPosts;
