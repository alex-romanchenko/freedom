import { IoArrowBack, IoChatbubbleEllipsesOutline } from 'react-icons/io5';
import { t } from '../../utils/i18n';

export default function MessageRequestPanel({ name, language, busy, error, onAction }) {
  return (
    <div className="message-request-screen">
      <button type="button" className="message-request-back secondary-btn" aria-label={t('close', language)} onClick={() => onAction('ignore')}>
        <IoArrowBack />
      </button>
      <div className="message-request-decoration" aria-hidden="true">
        <span /><span /><span />
      </div>
      <section className="message-request-card" aria-label={t('message_request', language)}>
        <IoChatbubbleEllipsesOutline aria-hidden="true" />
        <h2>{t('message_request', language)}</h2>
        <p>{t('message_request_description', language).replace('{name}', () => name || '')}</p>
        {error && <p role="alert">{t('message_request_error', language)}</p>}
        <div className="message-request-actions">
          <button type="button" className="primary-btn" disabled={busy} onClick={() => onAction('open')}>{t('message_request_open', language)}</button>
          <button type="button" className="secondary-btn" disabled={busy} onClick={() => onAction('ignore')}>{t('ignore', language)}</button>
          <button type="button" className="danger-confirm-btn" disabled={busy} onClick={() => onAction('block')}>{t('message_request_block', language)}</button>
        </div>
      </section>
    </div>
  );
}
