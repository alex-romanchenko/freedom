import { useState } from 'react';
import {
  likePostApi,
  unlikePostApi,
  updatePostApi,
  deletePostApi,
} from '../api/postsApi';
import { getFileUrl } from '../api/fileUrl';
import PostEngagement from './PostEngagement';
import { t } from '../utils/i18n';

function PostCard({
  post,
  onUserClick,
  onPostClick,
  canManage = false,
  canReport = false,
  onPostChanged,
  language,
}) {
  const [liked, setLiked] = useState(Boolean(post.is_liked));
  const [likesCount, setLikesCount] = useState(Number(post.likes_count) || 0);
  const [isEditing, setIsEditing] = useState(false);
  const [editedText, setEditedText] = useState(post.text);
  const [showDeleteConfirm, setShowDeleteConfirm] = useState(false);

  const handleLike = async () => {
    try {
      if (liked) {
        await unlikePostApi(post.id);
        setLiked(false);
        setLikesCount((prev) => Math.max(prev - 1, 0));
      } else {
        await likePostApi(post.id);
        setLiked(true);
        setLikesCount((prev) => prev + 1);
      }
    } catch (err) {
      console.error(err);
    }
  };

  const savePost = async () => {
    if (!editedText.trim()) return;

    await updatePostApi(post.id, { text: editedText.trim() });
    setIsEditing(false);
    onPostChanged && onPostChanged();
  };

  const removePost = async () => {
    await deletePostApi(post.id);
    setShowDeleteConfirm(false);
    onPostChanged && onPostChanged();
  };

 

  return (
    <>
      <div
        className={`post-card ${isEditing ? 'post-card-editing' : ''}`}
        onClick={() => {
          if (!isEditing) {
            onPostClick && onPostClick(post);
          }
        }}
      >
        <div className="post-header">
          <div>
            <button
              className="user-button"
              onClick={(e) => {
                e.stopPropagation();
                onUserClick && onUserClick(post.username);
              }}
            >
              {post.display_name}
            </button>

            <span className="username"> @{post.username}</span>
          </div>

          {canManage && (
            <div
              className="post-actions"
              onClick={(e) => e.stopPropagation()}
            >
              <button onClick={() => setIsEditing((prev) => !prev)}>
                {isEditing ? t('cancel', language) : t('edit', language)}
              </button>

              <button
                className="danger-btn"
                onClick={() => setShowDeleteConfirm(true)}
              >
                {t('delete', language)}
              </button>
            </div>
          )}
        </div>

        {isEditing ? (
          <div
            className="post-edit-box"
            onClick={(e) => e.stopPropagation()}
          >
            <textarea
              className="post-edit-textarea"
              value={editedText}
              onChange={(e) => setEditedText(e.target.value)}
              maxLength={280}
              placeholder={t('edit_post_placeholder', language)}
            />

            <div className="post-edit-footer">
              <span className="username">
                {editedText.length}/280
              </span>

              <button className="primary-btn" onClick={savePost}>
                {t('save', language)}
              </button>
            </div>
          </div>
        ) : (
          <p>{post.text}</p>
        )}

        {post.image && (
          <img
            src={getFileUrl(post.image)}
            alt=""
          />
        )}

        {post.video && (
          <video
            src={getFileUrl(post.video)}
            controls
            playsInline
            className="post-video"
            onClick={(e) => e.stopPropagation()}
          />
        )}
             

        <PostEngagement
          post={post}
          liked={liked}
          likesCount={likesCount}
          commentsCount={post.comments_count || 0}
          canReport={canReport && !canManage}
          language={language}
          onLike={handleLike}
          onComment={() => onPostClick?.(post)}
          onUserClick={onUserClick}
        />
      </div>

      {showDeleteConfirm && (
        <div className="modal-overlay">
          <div className="delete-post-popup">
            <h3>{t('delete_post_question', language)}</h3>

            <p>
              {t('remove_post_confirm', language)}
            </p>

            <div className="modal-actions">
              <button
                className="secondary-btn"
                onClick={() => setShowDeleteConfirm(false)}
              >
                {t('cancel', language)}
              </button>

              <button
                className="danger-confirm-btn"
                onClick={removePost}
              >
                {t('delete', language)}
              </button>
            </div>
          </div>
        </div>
      )}
    </>
  );
}

export default PostCard;
