import {
  IoCallOutline,
  IoVideocamOutline,
  IoArrowBack,
  IoMic,
  IoMicOff,
  IoCameraReverseOutline,
  IoBookmarkOutline,
} from 'react-icons/io5';
import { getFileUrl } from '../../api/fileUrl';
import { getIdentityColors } from '../../utils/identityColors';
import { t } from '../../utils/i18n';
import ConversationSearch from './ConversationSearch';

function ChatHeader({
  selectedConv,
  onSearchResult,
  onOpenUser,
  onOpenGroupInfo,
  onOpenContactInfo,
  getChatStatus,
  groupTypingStatus,
  language,
  isInCall,
  isCalling,
  isVideoCall,
  endCall,
  startCall,
  callStatus,
  callDuration,
  isMuted,
  toggleMute,
  switchCamera,
  setSelectedConv,
}) {
  const isGroup = selectedConv?.type === 'group';
  const isSaved = selectedConv?.type === 'saved' || selectedConv?.is_saved === true;
  const displayName = isSaved
    ? t('saved_messages', language)
    : selectedConv?.display_name;
  const identity = getIdentityColors(
    selectedConv?.username || selectedConv?.display_name || selectedConv?.id
  );
  const status = isSaved
    ? ''
    : isGroup
    ? groupTypingStatus || t('group_chat', language)
    : getChatStatus();
  return (
    <div className="chat-header">
      <button
        className="mobile-back-btn"
        onClick={() => setSelectedConv(null)}
      >
        <IoArrowBack />
      </button>

      <div
        onClick={() => {
          if (isGroup) onOpenGroupInfo?.();
          else onOpenContactInfo?.();
        }}
        style={{ cursor: 'pointer' }}
      >
        {isSaved ? (
          <div className="chat-header-avatar-placeholder saved-messages-avatar">
            <IoBookmarkOutline />
          </div>
        ) : selectedConv.avatar ? (
          <img
            className="chat-header-avatar"
            src={getFileUrl(selectedConv.avatar)}
            alt=""
          />
        ) : (
          <div
            className="chat-header-avatar-placeholder"
            style={{
              backgroundColor: identity.background,
              color: identity.foreground,
            }}
          >
            {displayName?.[0] || '?'}
          </div>
        )}
      </div>

      <div className="chat-header-info">
        <div
          className="chat-header-name"
          onClick={() => {
            if (isGroup) onOpenGroupInfo?.();
            else onOpenContactInfo?.();
          }}
          style={{ cursor: 'pointer' }}
        >
          {displayName}
        </div>

        <span
          className={`chat-header-status ${
            !isGroup && status === 'online' ? 'online' : ''
          } ${isGroup && groupTypingStatus ? 'typing' : ''}`}
        >
          {status}
        </span>
      </div>

      <div className="chat-header-actions">
        <ConversationSearch conversation={selectedConv} language={language} onResult={onSearchResult} />
        {!isGroup && !isSaved && (
  <>
    {isInCall || isCalling ? (
      <button
        className="video-control-btn end-call-btn"
        onClick={endCall}
      >
        <IoCallOutline />
      </button>
    ) : (
      <>
        <button
          className="call-btn"
          onClick={() => startCall(selectedConv.user_id, false)}
        >
          <IoCallOutline />
        </button>

        <button
          className="call-btn"
          onClick={() => startCall(selectedConv.user_id, true)}
        >
          <IoVideocamOutline />
        </button>
      </>
    )}
  </>
)}

      </div>
      {!isGroup && !isSaved && callStatus && (
        <div className="call-status">
          <span>{callStatus}</span>

          {isInCall && (
            <span className="call-timer">
              {String(Math.floor(callDuration / 60)).padStart(2, '0')}
              :
              {String(callDuration % 60).padStart(2, '0')}
            </span>
          )}
        </div>
      )}

      {!isGroup && !isSaved && isInCall && !isVideoCall && (
        <button
          className={`mute-btn ${isMuted ? 'muted' : ''}`}
          onClick={toggleMute}
        >
          {isMuted ? <IoMicOff /> : <IoMic />}
        </button>
      )}
  
    </div>
  );
}

export default ChatHeader;
