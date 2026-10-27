import { useEffect, useState } from 'react';
import { formatChatDate } from '../../utils/chatDates';

export default function FloatingChatDate({ containerRef, conversationId, language }) {
  const [date, setDate] = useState('');
  const [visible, setVisible] = useState(false);

  useEffect(() => {
    const container = containerRef.current;
    if (!container) return;
    let frame;
    let timer;
    setVisible(false);
    const update = () => {
      frame = null;
      const items = container.querySelectorAll('.message-list-item[data-message-date]');
      const top = container.getBoundingClientRect().top + 12;
      // Find the first message intersecting the top of the viewport.
      let left = 0;
      let right = items.length - 1;
      let index = -1;
      while (left <= right) {
        const middle = Math.floor((left + right) / 2);
        if (items[middle].getBoundingClientRect().bottom > top) {
          index = middle;
          right = middle - 1;
        } else left = middle + 1;
      }
      if (index === -1) return;
      setDate(items[index].dataset.messageDate);
      setVisible(true);
      clearTimeout(timer);
      timer = setTimeout(() => setVisible(false), 850);
    };
    const onScroll = () => {
      if (frame == null) frame = requestAnimationFrame(update);
    };
    container.addEventListener('scroll', onScroll, { passive: true });
    return () => {
      container.removeEventListener('scroll', onScroll);
      if (frame != null) cancelAnimationFrame(frame);
      clearTimeout(timer);
    };
  }, [containerRef, conversationId]);

  return <div className={`chat-floating-date ${visible ? 'visible' : ''}`} aria-hidden="true">
    <span className="chat-date-badge">{formatChatDate(date, language)}</span>
  </div>;
}
