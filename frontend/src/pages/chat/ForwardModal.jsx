import { getFileUrl } from '../../api/fileUrl';
import { getIdentityColors } from '../../utils/identityColors';
import { IoBookmarkOutline } from 'react-icons/io5';
import { t } from '../../utils/i18n';

function ForwardModal({
  forwardMessageData,
  conversations,
  selectedConv,
  sendForwardMessage,
  setForwardMessageData,
  language,
}) {
  if (!forwardMessageData) return null;

  return (
    <div className="modal-overlay">
      <div className="forward-popup">
        <h3>Forward message</h3>

        {conversations.filter((c) => c.id !== selectedConv?.id).length === 0 ? (
          <p className="username">
            No other conversations to forward this message.
          </p>
        ) : (
          <div className="forward-list">
            {conversations
              .filter((c) => c.id !== selectedConv?.id)
              .map((conversation) => {
                const isSaved =
                  conversation.type === 'saved' || conversation.is_saved === true;
                const displayName = isSaved
                  ? t('saved_messages', language)
                  : conversation.display_name;
                return <button
                  key={conversation.id}
                  className="forward-user"
                  onClick={() => sendForwardMessage(conversation)}
                >
                  {isSaved ? (
                    <div className="forward-avatar-placeholder saved-messages-avatar">
                      <IoBookmarkOutline />
                    </div>
                  ) : conversation.avatar ? (
                    <img
                      src={getFileUrl(conversation.avatar)}
                      alt=""
                    />
                  ) : (
                    <div
                      className="forward-avatar-placeholder"
                      style={{
                        backgroundColor: getIdentityColors(
                          conversation.user_id || conversation.id || conversation.username
                        ).background,
                        color: getIdentityColors(
                          conversation.user_id || conversation.id || conversation.username
                        ).foreground,
                      }}
                    >
                      {displayName?.[0] || '?'}
                    </div>
                  )}

                  <span>{displayName}</span>
                </button>
              })}
          </div>
        )}

        <button
          className="secondary-btn"
          onClick={() => setForwardMessageData(null)}
        >
          Cancel
        </button>
      </div>
    </div>
  );
}

export default ForwardModal;
