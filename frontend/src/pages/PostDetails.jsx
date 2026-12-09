import { useEffect, useId, useRef, useState } from 'react';
import api from '../api/api';
import EmojiPicker from 'emoji-picker-react';
import PostEngagement from '../components/PostEngagement';
import {
  likePostApi,
  unlikePostApi,
  updatePostApi,
  deletePostApi,
} from '../api/postsApi';
import { getFileUrl } from '../api/fileUrl';
import { getIdentityAvatarStyle } from '../utils/identityColors';
import {
  IoArrowBack,
  IoArrowUndoOutline,
  IoClose,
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
  const [liked, setLiked] = useState(Boolean(post.is_liked));
  const [likesCount, setLikesCount] = useState(Number(post.likes_count) || 0);
  const [isEditing, setIsEditing] = useState(false);
  const [editedText, setEditedText] = useState(post.text);
  const [fullscreen, setFullscreen] = useState(false);
  const [replyingTo, setReplyingTo] = useState(null);
  const [commentToDelete, setCommentToDelete] = useState(null);
  const [deletingComment, setDeletingComment] = useState(false);
  const [deleteCommentFailed, setDeleteCommentFailed] = useState(false);

  const emojiRef = useRef(null);
  const deleteDialogRef = useRef(null);
  const deleteDialogTitleId = useId();
  const deleteDialogDescriptionId = useId();
  const emojiButtonRef = useRef(null);
  const commentInputRef = useRef(null);
  const currentUser = JSON.parse(localStorage.getItem('user'));
  const isOwner = post.user_id != null
    ? Number(currentUser?.id) === Number(post.user_id)
    : currentUser?.username === post.username;

  const loadComments = async () => {
    const res = await api.get(`/posts/${post.id}/comments`);
    setComments(res.data);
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

  const confirmDeleteComment = async () => {
    if (commentToDelete === null || deletingComment) return;

    const id = commentToDelete;
    setDeletingComment(true);
    setDeleteCommentFailed(false);
    try {
      await api.delete(`/posts/comments/${id}`);
    } catch {
      setDeleteCommentFailed(true);
      return;
    } finally {
      setDeletingComment(false);
    }

    setReplyingTo((comment) => comment?.id === id ? null : comment);
    setComments((previous) => previous
      .filter((comment) => comment.id !== id)
      .map((comment) => comment.parent_comment_id === id
        ? { ...comment, parent_comment_id: null }
        : comment));
    setCommentToDelete(null);
    onPostChanged?.();
  };

  useEffect(() => {
    if (commentToDelete === null) return;
    const dialog = deleteDialogRef.current;
    dialog.showModal();
    return () => dialog.close();
  }, [commentToDelete]);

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

  useEffect(() => {
    window.scrollTo(0, 0);
    const controller = new AbortController();
    api.get(`/posts/${post.id}/comments`, { signal: controller.signal })
      .then(({ data }) => {
        if (!controller.signal.aborted) setComments(data);
      })
      .catch((error) => {
        if (!controller.signal.aborted) console.error('Load comments error:', error);
      });
    return () => controller.abort();
  }, [post.id]);

  useEffect(() => {
    const handleClickOutside = (e) => {
      if (emojiRef.current && !emojiRef.current.contains(e.target) && !emojiButtonRef.current?.contains(e.target)) {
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
        <button type="button" onClick={onBack} className="back-btn" aria-label={t('post_back', language)}>
          <IoArrowBack />
        </button>

        <h3>{t('post_details_title', language)}</h3>
      </div>

      <article className="post-detail-card">
        <div className="post-header">
          <div>
            <button type="button" className="user-button" onClick={() => onUserClick(post.username)}>
              {post.display_name}
            </button>
            <span className="username"> @{post.username}</span>
          </div>

          {isOwner && (
            <div className="post-actions">
              <button onClick={() => setIsEditing((prev) => !prev)}>
                {t(isEditing ? 'cancel' : 'edit', language)}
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
              className="post-edit-textarea"
              value={editedText}
              onChange={(event) => setEditedText(event.target.value)}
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
          <video className="post-big-video" src={getFileUrl(post.video)} controls playsInline />
        )}

        <PostEngagement
          post={post}
          liked={liked}
          likesCount={likesCount}
          commentsCount={comments.length}
          canReport={Boolean(currentUser) && !isOwner}
          language={language}
          onLike={handleLike}
          onComment={() => commentInputRef.current?.focus()}
          onUserClick={onUserClick}
        />
      </article>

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
                type="button"
                className="post-comment-delete"
                aria-label={t('delete_comment', language)}
                title={t('delete_comment', language)}
                aria-haspopup="dialog"
                onClick={() => {
                  setDeleteCommentFailed(false);
                  setCommentToDelete(comment.id);
                }}
              >
                <IoClose aria-hidden="true" />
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
          ref={commentInputRef}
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
            ref={emojiButtonRef}
            aria-label={t('post_emoji', language)}
            aria-expanded={showEmoji}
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
              theme="auto"
              width="100%"
              searchPlaceholder={t('search', language)}
              onEmojiClick={(emojiData) => {
                setText((prev) => prev + emojiData.emoji);
              }}
            />
          </div>
        )}
      </div>

      {commentToDelete !== null && (
        <dialog
          ref={deleteDialogRef}
          className="delete-post-popup delete-comment-dialog"
          aria-labelledby={deleteDialogTitleId}
          aria-describedby={deleteDialogDescriptionId}
          onCancel={(event) => {
            event.preventDefault();
            if (!deletingComment) setCommentToDelete(null);
          }}
        >
          <h3 id={deleteDialogTitleId}>{t('delete_comment', language)}</h3>
          <p id={deleteDialogDescriptionId}>{t('delete_comment_confirm', language)}</p>
          {deleteCommentFailed && <p role="alert">{t('delete_comment_error', language)}</p>}
          <div className="modal-actions">
            <button type="button" className="secondary-btn" disabled={deletingComment} onClick={() => setCommentToDelete(null)}>
              {t('cancel', language)}
            </button>
            <button type="button" className="danger-confirm-btn" disabled={deletingComment} onClick={confirmDeleteComment}>
              {t('delete', language)}
            </button>
          </div>
        </dialog>
      )}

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

    </div>
  );
}
