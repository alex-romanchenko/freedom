import { useEffect, useId, useRef, useState } from 'react';
import api from '../api/api';
import { t } from '../utils/i18n';

const reasons = ['spam', 'harassment', 'hate', 'sexual', 'violence', 'scam', 'other'];

export default function PostReportDialog({ post, language, onClose }) {
  const dialog = useRef(null);
  const titleId = useId();
  const [reason, setReason] = useState('');
  const [details, setDetails] = useState('');
  const [status, setStatus] = useState('idle');
  const submitting = status === 'submitting';
  const sent = status === 'sent';
  const label = (key) => t(key, language);

  useEffect(() => {
    const element = dialog.current;
    element.showModal();
    return () => element.close();
  }, []);

  async function submit(event) {
    event.preventDefault();
    if (!reason || submitting || sent) return;

    setStatus('submitting');
    try {
      await api.post('/safety/reports', {
        entityType: 'post',
        entityId: post.id,
        reportedUserId: post.user_id,
        reason,
        details: details.trim(),
      });
      setStatus('sent');
    } catch {
      setStatus('error');
    }
  }

  return (
    <dialog
      ref={dialog}
      className="post-report-dialog"
      aria-labelledby={titleId}
      onCancel={(event) => {
        event.preventDefault();
        if (!submitting) onClose();
      }}
    >
      <h2 id={titleId}>{label('report_post')}</h2>
      {sent ? (
        <>
          <p role="status">{label('report_sent')}</p>
          <div className="modal-actions">
            <button type="button" className="primary-btn" onClick={onClose}>
              {label('close')}
            </button>
          </div>
        </>
      ) : (
        <form onSubmit={submit}>
          <fieldset disabled={submitting}>
            <legend>{label('report_reason')}</legend>
            {reasons.map((value) => (
              <label className="post-report-reason" key={value}>
                <input
                  type="radio"
                  name="reason"
                  value={value}
                  checked={reason === value}
                  onChange={() => setReason(value)}
                />
                {label(`report_${value}`)}
              </label>
            ))}
            <label className="post-report-details">
              {label('report_details')}
              <textarea
                rows={3}
                maxLength={1000}
                value={details}
                onChange={(event) => setDetails(event.target.value)}
              />
            </label>
          </fieldset>
          {status === 'error' && <p role="alert">{label('report_error')}</p>}
          <div className="modal-actions">
            <button type="button" className="secondary-btn" onClick={onClose} disabled={submitting}>
              {label('cancel')}
            </button>
            <button type="submit" className="primary-btn" disabled={!reason || submitting}>
              {label('report_submit')}
            </button>
          </div>
        </form>
      )}
    </dialog>
  );
}
