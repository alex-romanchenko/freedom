import { useEffect, useState } from 'react';
import api from '../../api/api';
import ChatSearchResult from './ChatSearchResult';
import { IoSearchOutline, IoClose, IoCalendarOutline } from 'react-icons/io5';

export default function ConversationSearch({ conversation, language, onResult }) {
  const [open, setOpen] = useState(false);
  const [query, setQuery] = useState('');
  const [results, setResults] = useState([]);
  const [calendar, setCalendar] = useState(false);
  const [date, setDate] = useState('');
  const [state, setState] = useState('');
  useEffect(() => { setOpen(false); setQuery(''); setCalendar(false); }, [conversation.id]);
  useEffect(() => {
    let active = true;
    setResults([]);
    if (!query.trim()) { setState(''); return; }
    setState('…');
    const timer = setTimeout(() => {
      api.get('/messages/search', { params: { q: query.trim(), conversationId: conversation.id, limit: 50 } }).then(({ data }) => {
        if (active) { setResults(data); setState(data.length ? '' : language === 'uk' ? 'Нічого не знайдено' : 'No results'); }
      }).catch(() => active && setState('Search failed'));
    }, 320);
    return () => { active = false; clearTimeout(timer); };
  }, [query, conversation.id, language]);
  return <div className={`conversation-search ${open ? 'open' : ''}`}>
    <button className="call-btn" aria-label="Search messages" onClick={() => setOpen(!open)}><IoSearchOutline /></button>
    <div className="conversation-search-expand">
      <input placeholder={language === 'uk' ? 'Пошук у чаті' : 'Search messages'} value={query} onChange={(event) => setQuery(event.target.value)} />
      <button onClick={() => { setQuery(''); setOpen(false); setCalendar(false); }} aria-label="Close search"><IoClose /></button>
      <button onClick={() => setCalendar(!calendar)} aria-label="Jump to date"><IoCalendarOutline /></button>
    </div>
    {open && query.trim() && <div className="conversation-search-results">{state && <p>{state}</p>}{results.map((result) => <ChatSearchResult key={result.messageId} result={result} query={query} language={language} onClick={() => onResult(result)} />)}</div>}
    {open && calendar && <form className="conversation-calendar" onSubmit={async (event) => {
      event.preventDefault(); if (!date) return;
      try {
        const { data } = await api.get(`/messages/${conversation.id}`, { params: { after: new Date(`${date}T00:00:00`).toISOString(), limit: 1 } });
        if (data[0]) { onResult({ conversationId: conversation.id, messageId: data[0].id, createdAt: data[0].created_at }); setCalendar(false); setState(''); }
        else setState(language === 'uk' ? 'Після цієї дати повідомлень немає' : 'No messages after this date');
      } catch { setState('Error'); }
    }}><input type="date" value={date} onChange={(event) => setDate(event.target.value)} required /><button className="primary-btn">{language === 'uk' ? 'Перейти до дати' : 'Jump to date'}</button>{state && <p>{state}</p>}</form>}
  </div>;
}
