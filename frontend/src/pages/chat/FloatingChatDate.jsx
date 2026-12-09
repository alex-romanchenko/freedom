import { useEffect, useState } from 'react';
import { formatChatDate, messageDayKey } from '../../utils/chatDates';

export default function FloatingChatDate({ containerRef, conversationId, language }) {
  const [date, setDate] = useState('');
  const [visible, setVisible] = useState(false);

  useEffect(() => {
    const container = containerRef.current;
    if (!container) return;
    const items = container.getElementsByClassName('message-list-item');
    let frame;
    let timer;
    let lastDay;
    setVisible(false);
    const update = () => {
      frame = null;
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
      const messageDate = items[index].dataset.messageDate;
      const day = messageDayKey(messageDate);
      if (day !== lastDay) {
        lastDay = day;
        setDate(formatChatDate(messageDate, language));
      }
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
  }, [containerRef, conversationId, language]);

  return <div className={`chat-floating-date ${visible ? 'visible' : ''}`} aria-hidden="true">
    <span className="chat-date-badge">{date}</span>
  </div>;
}
