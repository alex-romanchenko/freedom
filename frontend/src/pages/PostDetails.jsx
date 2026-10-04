import { useEffect, useRef, useState } from 'react';
import api from '../api/api';
import EmojiPicker from 'emoji-picker-react';
import {
  likePostApi,
  unlikePostApi,
  updatePostApi,
  deletePostApi,
} from '../api/postsApi';
import { getFileUrl } from '../api/fileUrl';
import { getIdentityAvatarStyle } from '../utils/identityColors';
import {
  IoHeartOutline,
  IoHeart,
  IoArrowBack,
  IoArrowUndoOutline,
  IoClose,
  IoShareSocialOutline,
} from 'react-icons/io5';
import { t } from '../utils/i18n';

export default function PostDetails({
  post,
  onBack,
  onUserClick,
  onPostChanged,
  language,
}) {
  const [comments, setComments] = useState([]);
  const [text, setText] = useState('');
  const [showEmoji, setShowEmoji] = useState(false);
  const [likesUsers, setLikesUsers] = useState([]);
  const [likesOpen, setLikesOpen] = useState(false);
  const [liked, setLiked] = useState(Boolean(post.is_liked));
  const [likesCount, setLikesCount] = useState(Number(post.likes_count) || 0);
  const [isEditing, setIsEditing] = useState(false);
  const [editedText, setEditedText] = useState(post.text);
  const [fullscreen, setFullscreen] = useState(false);
  const [replyingTo, setReplyingTo] = useState(null);

  const emojiRef = useRef(null);
  const currentUser = JSON.parse(localStorage.getItem('user'));
  const isOwner = Number(currentUser?.id) === Number(post.user_id);

  const loadComments = async () => {
    const res = await api.get(`/posts/${post.id}/comments`);
    setComments(res.data);
  };

  const loadLikes = async () => {
    const res = await api.get(`/posts/${post.id}/likes`);
    setLikesUsers(res.data);
    setLikesOpen(true);
  };

  const handleLike = async () => {
    if (liked) {
      await unlikePostApi(post.id);
      setLiked(false);
      setLikesCount((prev) => Math.max(prev - 1, 0));
    } else {
      await likePostApi(post.id);
      setLiked(true);
      setLikesCount((prev) => prev + 1);
    }

    onPostChanged && onPostChanged();
  };

  const addComment = async () => {
    if (!text.trim()) return;

    await api.post(`/posts/${post.id}/comments`, {
      text: text.trim(),
      ...(replyingTo ? { parentCommentId: replyingTo.id } : {}),
    });

    setText('');
    setReplyingTo(null);
    await loadComments();
    onPostChanged && onPostChanged();
  };

  const deleteComment = async (id) => {
    await api.delete(`/posts/comments/${id}`);
    if (replyingTo?.id === id) setReplyingTo(null);
    await loadComments();
    onPostChanged && onPostChanged();
  };

  const savePost = async () => {
    await updatePostApi(post.id, { text: editedText });
    setIsEditing(false);
    onPostChanged && onPostChanged();
  };

  const removePost = async () => {
    if (!window.confirm(t('delete_post_question', language))) return;

    await deletePostApi(post.id);
    onBack();
  };

  const sharePost = async () => {
    const content = [
      post.text,
      post.image && getFileUrl(post.image),
      post.video && getFileUrl(post.video),
    ].filter(Boolean).join('\n');
    try {
      if (navigator.share) {
        await navigator.share({ text: content });
      } else if (navigator.clipboard) {
        await navigator.clipboard.writeText(content);
      }
    } catch (error) {
      if (error?.name !== 'AbortError') console.error('Share post error:', error);
    }
  };

  useEffect(() => {
    loadComments();
  }, [post.id]);

  useEffect(() => {
    const handleClickOutside = (e) => {
      if (emojiRef.current && !emojiRef.current.contains(e.target)) {
        setShowEmoji(false);
      }
    };

    document.addEventListener('mousedown', handleClickOutside);

    return () => {
      document.removeEventListener('mousedown', handleClickOutside);
    };
  }, []);

  return (
    <div className="post-details">
      <div className="post-details-header">
        <button onClick={onBack} className="back-btn">
          <IoArrowBack />
        </button>

        <h3>{t('post', language)}</h3>
      </div>

      <div className="post-header">
        <div
          onClick={() => onUserClick(post.username)}
          style={{ cursor: 'pointer' }}
        >
          <strong>{post.display_name}</strong>
          <span className="username"> @{post.username}</span>
        </div>

        {isOwner && (
          <div className="post-actions">
            <button onClick={() => setIsEditing((prev) => !prev)}>
              {t('edit', language)}
            </button>

            <button className="danger-btn" onClick={removePost}>
              {t('delete', language)}
            </button>
          </div>
        )}
      </div>

      {isEditing ? (
        <div className="post-edit-box">
          <textarea
            value={editedText}
            onChange={(e) => setEditedText(e.target.value)}
            maxLength={280}
          />

          <button className="primary-btn" onClick={savePost}>
            {t('save', language)}
          </button>
        </div>
      ) : (
        <p className="post-text">{editedText}</p>
      )}

      {post.image && (
        <img
          className="post-big-image"
          src={getFileUrl(post.image)}
          alt=""
          onClick={() => setFullscreen(true)}
        />  
      )}
      {post.video && (
        <video
          className="post-big-video"
          src={getFileUrl(post.video)}
          controls
          playsInline
        />
      )}

      <div className="photo-modal-actions post-details-like-row">
        <button
          className={`like-btn ${liked ? 'liked' : ''}`}
          onClick={handleLike}
        >
          {liked ? <IoHeart /> : <IoHeartOutline />}
        </button>

        <button className="likes-count" onClick={loadLikes}>
          {likesCount} {t('likes', language)}
        </button>

        <span className="photo-comments-count">
          💬 {comments.length}
        </span>
        <button className="post-inline-action" onClick={sharePost} aria-label={t('share', language)}>
          <IoShareSocialOutline />
        </button>
      </div>

      <div className="post-comments">
        {comments.length === 0 && (
          <p className="username">{t('no_comments', language)}</p>
        )}

        {comments.map((comment) => (
          <div
            className={`photo-comment ${comment.parent_comment_id ? 'comment-reply' : ''}`}
            key={comment.id}
          >
            {comment.avatar ? (
              <img
                src={getFileUrl(comment.avatar)}
                alt=""
              />
            ) : (
              <div className="photo-comment-avatar" style={getIdentityAvatarStyle(comment.username || comment.user_id)}>
                {comment.display_name?.[0] || '?'}
              </div>
            )}

            <div className="photo-comment-body">
              <strong>{comment.display_name}</strong>
              {comment.parent_comment_id && (
                <div className="comment-reply-target">
                  <IoArrowUndoOutline />
                  <span>
                    {comment.reply_to_display_name || comment.reply_to_username}
                  </span>
                </div>
              )}
              <p>{comment.text}</p>
              <button
                type="button"
                className="comment-reply-button"
                onClick={() => setReplyingTo(comment)}
              >
                <IoArrowUndoOutline />
                {t('reply', language)}
              </button>
            </div>

            {Number(currentUser?.id) === Number(comment.user_id) && (
              <button
                className="photo-comment-delete"
                onClick={() => deleteComment(comment.id)}
              >
                ×
              </button>
            )}
          </div>
        ))}
      </div>

      <div className="comment-form">
        {replyingTo && (
          <div className="comment-replying-bar">
            <span>
              {t('replying_to', language).replace(
                '{name}',
                replyingTo.display_name || replyingTo.username || '',
              )}
            </span>
            <button
              type="button"
              onClick={() => setReplyingTo(null)}
              aria-label={t('cancel', language)}
            >
              <IoClose />
            </button>
          </div>
        )}
        <textarea
          className="comment-textarea"
          value={text}
          onChange={(e) => setText(e.target.value)}
          placeholder={t('add_comment', language)}
          rows={1}
        />

        <div className="comment-actions">
          <button
            type="button"
            className="emoji-btn"
            onClick={(e) => {
              e.stopPropagation();
              setShowEmoji((prev) => !prev);
            }}
          >
            😊
          </button>

          <button className="primary-btn" onClick={addComment}>
            {t('comment', language)}
          </button>
        </div>

        {showEmoji && (
          <div
            className="photo-emoji-picker-wrap"
            ref={emojiRef}
            onClick={(e) => e.stopPropagation()}
          >
            <EmojiPicker
              onEmojiClick={(emojiData) => {
                setText((prev) => prev + emojiData.emoji);
              }}
            />
          </div>
        )}
      </div>

      {fullscreen && (
        <div
          className="image-preview-overlay"
          onClick={() => setFullscreen(false)}
        >
          <img
            src={getFileUrl(post.image)}
            alt=""
          />
        </div>
      )}

      {likesOpen && (
        <div className="modal-overlay">
          <div className="likes-popup">
            <h3>{t('liked_by', language)}</h3>

            {likesUsers.length === 0 && (
              <p className="username">{t('no_likes', language)}</p>
            )}

            {likesUsers.map((user) => (
              <div className="likes-user" key={user.id}>
                {user.avatar ? (
                  <img
                    src={getFileUrl(user.avatar)}
                    alt=""
                  />
                ) : (
              <div className="likes-avatar" style={getIdentityAvatarStyle(user.username || user.id)}>
                    {user.display_name?.[0] || '?'}
                  </div>
                )}

                <div>
                  <strong>{user.display_name}</strong>
                  <p>@{user.username}</p>
                </div>
              </div>
            ))}

            <button
              className="secondary-btn"
              onClick={() => setLikesOpen(false)}
            >
              {t('close', language)}
            </button>
          </div>
        </div>
      )}
    </div>
  );
}
