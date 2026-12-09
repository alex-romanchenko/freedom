import { useState } from 'react';
import { createPortal } from 'react-dom';
import { IoChatbubbleOutline, IoFlagOutline, IoHeart, IoHeartOutline, IoShareSocialOutline } from 'react-icons/io5';
import { getFileUrl } from '../api/fileUrl';
import { t } from '../utils/i18n';
import PostLikesDialog from './PostLikesDialog';
import PostReportDialog from './PostReportDialog';

export default function PostEngagement({
  post, liked, likesCount, commentsCount, canReport, language, onLike, onComment, onUserClick,
}) {
  const [dialog, setDialog] = useState(null);

  async function sharePost() {
    const text = [
      post.text,
      post.image && getFileUrl(post.image),
      post.video && getFileUrl(post.video),
    ].filter(Boolean).join('\n');

    try {
      if (navigator.share) await navigator.share({ text });
      else if (navigator.clipboard) await navigator.clipboard.writeText(text);
    } catch (error) {
      if (error?.name !== 'AbortError') console.error('Share post error:', error);
    }
  }

  return (
    <>
      <div className="post-engagement" onClick={(event) => event.stopPropagation()}>
        <button type="button" className={`like-btn ${liked ? 'liked' : ''}`} aria-label={t('like_post', language)} aria-pressed={liked} onClick={onLike}>
          {liked ? <IoHeart /> : <IoHeartOutline />}
        </button>
        {likesCount > 0 ? (
          <button
            type="button"
            className="likes-count post-likes-trigger"
            aria-label={t('likes_count_open', language).replace('{count}', likesCount)}
            aria-haspopup="dialog"
            onClick={() => setDialog('likes')}
          >
            {likesCount}
          </button>
        ) : <span className="username">{likesCount}</span>}
        <button type="button" className="post-inline-action" aria-label={t('comment', language)} onClick={onComment}>
          <IoChatbubbleOutline />
        </button>
        <span className="username">{commentsCount}</span>
        <button type="button" className="post-inline-action" aria-label={t('share', language)} onClick={sharePost}>
          <IoShareSocialOutline />
        </button>
        {canReport && (
          <button
            type="button"
            className="post-inline-action post-report-action"
            aria-label={t('report_post', language)}
            title={t('report_post', language)}
            onClick={() => setDialog('report')}
          >
            <IoFlagOutline aria-hidden="true" />
          </button>
        )}
      </div>
      {dialog && createPortal(
        <div onClick={(event) => event.stopPropagation()}>
          {dialog === 'likes' ? (
            <PostLikesDialog postId={post.id} language={language} onClose={() => setDialog(null)} onUserClick={onUserClick} />
          ) : (
            <PostReportDialog post={post} language={language} onClose={() => setDialog(null)} />
          )}
        </div>,
        document.body,
      )}
    </>
  );
}
