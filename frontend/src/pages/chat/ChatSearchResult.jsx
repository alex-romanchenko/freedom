import { getFileUrl } from '../../api/fileUrl';
import { getIdentityAvatarStyle } from '../../utils/identityColors';
import { getReplyMessagePreview } from '../../utils/replyMessage';
import { t } from '../../utils/i18n';
import { IoBookmarkOutline } from 'react-icons/io5';

export function highlightedSearchPreview(text, query) {
  const value = String(text || '').replace(/\s+/g, ' ').trim();
  const needle = query.trim();
  const index = value.toLocaleLowerCase().indexOf(needle.toLocaleLowerCase());
  const start = index > 45 ? index - 35 : 0;
  const preview = (start ? '…' : '') + value.slice(start, start + 180);
  if (!needle) return preview;
  const parts = [];
  let offset = 0;
  const lower = preview.toLocaleLowerCase();
  let match = lower.indexOf(needle.toLocaleLowerCase());
  while (match !== -1) {
    parts.push(preview.slice(offset, match));
    parts.push(<mark key={match}>{preview.slice(match, match + needle.length)}</mark>);
    offset = match + needle.length;
    match = lower.indexOf(needle.toLocaleLowerCase(), offset);
  }
  parts.push(preview.slice(offset));
  return parts;
}

export default function ChatSearchResult({ result, query, language, onClick }) {
  const name = result.isSaved ? t('saved_messages', language) : result.displayName || result.senderName || result.username || '?';
  const date = new Date(result.createdAt);
  const locale = language === 'uk' ? 'uk-UA' : language === 'ru' ? 'ru-RU' : 'en-US';
  const today = date.toDateString() === new Date().toDateString();
  const timestamp = date.toLocaleString(locale, today ? { hour: '2-digit', minute: '2-digit' } : { day: 'numeric', month: 'short' });
  const text = getReplyMessagePreview(result.text) || result.fileName || t('media', language);
  return <button type="button" className="chat-search-result" onClick={onClick}>
    {result.isSaved ? <span className="chat-search-avatar saved-messages-avatar"><IoBookmarkOutline /></span>
      : result.avatar ? <img className="chat-search-avatar" src={getFileUrl(result.avatar)} alt="" loading="lazy" />
        : <span className="chat-search-avatar" style={getIdentityAvatarStyle(result.username || result.userId || result.conversationId)}>{name[0]}</span>}
    <span className="chat-search-result-content">
      <span className="chat-search-result-top"><strong>{name}</strong><time dateTime={date.toISOString()} title={date.toLocaleString(locale)}>{timestamp}</time></span>
      <span className="chat-search-result-preview">{highlightedSearchPreview(text, query)}</span>
    </span>
  </button>;
}
