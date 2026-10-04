export default function MessageStatus({ status }) {
  const icon = status === 'read' ? 'readed-msg' : status === 'delivered' ? 'delivered' : 'sent';
  return <img src={`/icons/${icon}.svg`} className="message-status-icon" alt="" />;
}
