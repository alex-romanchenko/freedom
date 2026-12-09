import { useEffect, useState } from 'react';
import socket from '../socket';
import { getFollowingPostsApi, getMyPostsApi } from '../api/postsApi';
import CreatePostForm from '../components/CreatePostForm';
import PostCard from '../components/PostCard';
import FeedRecommendations from '../components/FeedRecommendations';
import {
  dismissWhoToFollowApi,
  getWhoToFollowApi,
} from '../api/usersApi';
import { t } from '../utils/i18n';

const LIMIT = 20;

function Feed({ onOpenUser, onPostClick, language, currentUserId }) {
  const [activeTab, setActiveTab] = useState('following');
  const [posts, setPosts] = useState([]);
  const [offset, setOffset] = useState(0);
  const [loading, setLoading] = useState(false);
  const [hasMore, setHasMore] = useState(true);
  const [recommendations, setRecommendations] = useState([]);
  const [recommendationsLoading, setRecommendationsLoading] = useState(true);

  const loadRecommendations = async () => {
    setRecommendationsLoading(true);
    try {
      setRecommendations(await getWhoToFollowApi(20));
    } catch (error) {
      console.error(error);
    } finally {
      setRecommendationsLoading(false);
    }
  };

  useEffect(() => {
    loadRecommendations();
  }, []);

  const dismissRecommendation = async (user) => {
    setRecommendations((current) => current.filter((item) => item.id !== user.id));
    try {
      await dismissWhoToFollowApi(user.id);
    } catch (error) {
      console.error(error);
      loadRecommendations();
    }
  };

  const removeFollowedRecommendation = (user) => {
    setRecommendations((current) => current.filter((item) => item.id !== user.id));
  };

  const fetchPosts = async (reset = false) => {
    if (loading) return;

    setLoading(true);

    try {
      const currentOffset = reset ? 0 : offset;

      const data =
        activeTab === 'my'
          ? await getMyPostsApi(LIMIT, currentOffset)
          : await getFollowingPostsApi(LIMIT, currentOffset);

          if (reset) {
            setPosts(data);
          } else {
            setPosts((prev) => {
              const newPosts = data.filter(
                (post) => !prev.some((item) => item.id === post.id)
              );

              return [...prev, ...newPosts];
            });
          }

      setOffset((prev) => reset ? data.length : prev + data.length);
      setHasMore(data.length === LIMIT);
    } catch (err) {
      console.error(err);
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    setPosts([]);
    setOffset(0);
    setHasMore(true);
    fetchPosts(true);
  }, [activeTab]);

  const feedItems = [];
  const firstRecommendationAfter = posts.length <= 1 ? posts.length : 2;

  posts.forEach((post, index) => {
    feedItems.push(
      <PostCard
        key={`post-${post.id}`}
        post={post}
        onUserClick={onOpenUser}
        onPostClick={onPostClick}
        canManage={activeTab === 'my'}
        canReport={activeTab === 'following' && String(post.user_id) !== String(currentUserId)}
        language={language}
        onPostChanged={() => fetchPosts(true)}
      />
    );

    const shownPostCount = index + 1;
    if (
      recommendations.length > 0 &&
      firstRecommendationAfter > 0 &&
      shownPostCount >= firstRecommendationAfter &&
      (shownPostCount - firstRecommendationAfter) % 10 === 0
    ) {
      feedItems.push(
        <FeedRecommendations
          key={`recommendations-${shownPostCount}`}
          placement={`after-${shownPostCount}`}
          users={recommendations}
          language={language}
          onOpenUser={onOpenUser}
          onDismiss={dismissRecommendation}
          onFollowed={removeFollowedRecommendation}
        />
      );
    }
  });

  if (posts.length === 0 && recommendations.length > 0) {
    feedItems.push(
      <FeedRecommendations
        key="recommendations-empty-feed"
        placement="empty-feed"
        users={recommendations}
        language={language}
        onOpenUser={onOpenUser}
        onDismiss={dismissRecommendation}
        onFollowed={removeFollowedRecommendation}
      />
    );
  }

  useEffect(() => {
    const handleScroll = () => {
      const isBottom =
        window.innerHeight + window.scrollY >=
        document.body.offsetHeight - 200;

      if (isBottom && hasMore && !loading) {
        fetchPosts(false);
      }
    };

    window.addEventListener('scroll', handleScroll);

    return () => window.removeEventListener('scroll', handleScroll);
  }, [offset, hasMore, loading, activeTab]);

  useEffect(() => {
    const handleNewPost = (data) => {
      if (activeTab !== 'following') return;

      setPosts((prev) => {
        const exists = prev.some((post) => post.id === data.post.id);

        if (exists) return prev;

        return [data.post, ...prev];
      });

      setOffset((prev) => prev + 1);
    };

    socket.on('newPost', handleNewPost);

    return () => {
      socket.off('newPost', handleNewPost);
    };
  }, [activeTab]);

  return (
    <div className="feed-page">
      <div className="feed-tabs">
        <button
          className={activeTab === 'my' ? 'active' : ''}
          onClick={() => setActiveTab('my')}
        >
          {t('my_posts', language)}
        </button>

        <button
          className={activeTab === 'following' ? 'active' : ''}
          onClick={() => setActiveTab('following')}
        >
          {t('following_posts', language)}
        </button>
      </div>

      <CreatePostForm
        language={language}
        onPostCreated={() => fetchPosts(true)}
      />

      {posts.length === 0 && !loading && !recommendationsLoading && recommendations.length === 0 && (
        <p className="empty-text">
          {activeTab === 'my'
            ? t('you_have_no_posts', language)
            : t('no_following_posts', language)}
        </p>
      )}

      {feedItems}

      {loading && <p className="empty-text">{t('loading', language)}</p>}

      {!hasMore && posts.length > 0 && (
        <p className="empty-text">{t('no_more_posts', language)}</p>
      )}
    </div>
  );
}

export default Feed;
