import { useEffect, useRef, useState } from 'react';
import SearchCalendar from './SearchCalendar';
import api from '../../api/api';
import ChatSearchResult from './ChatSearchResult';
import { IoSearchOutline, IoClose, IoCalendarOutline } from 'react-icons/io5';

export default function ConversationSearch({ conversation, language, onResult }) {
  const [open, setOpen] = useState(false);
  const [showResults, setShowResults] = useState(false);
  const rootRef = useRef(null);
  useEffect(() => {
    const dismiss = (event) => { if (!rootRef.current?.contains(event.target)) { setShowResults(false); setCalendar(false); } };
    document.addEventListener('pointerdown', dismiss, true);
    return () => document.removeEventListener('pointerdown', dismiss, true);
  }, []);
  const [query, setQuery] = useState('');
  const [results, setResults] = useState([]);
  const [calendar, setCalendar] = useState(false);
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
  return <div ref={rootRef} className={`conversation-search ${open ? 'open' : ''}`}>
    <button className="call-btn" aria-label="Search messages" onClick={() => setOpen(!open)}><IoSearchOutline /></button>
    <div className="conversation-search-expand">
      <div className="conversation-search-field">
      <input placeholder={language === 'uk' ? 'Пошук у чаті' : 'Search messages'} value={query} onFocus={() => setShowResults(true)} onChange={(event) => { setQuery(event.target.value); setShowResults(true); setCalendar(false); }} />
      {open && showResults && !calendar && query.trim() && <div className="conversation-search-results">{state && <p>{state}</p>}{results.map((result) => <ChatSearchResult key={result.messageId} result={result} query={query} language={language} onClick={() => { setShowResults(false); onResult(result); }} />)}</div>}
      </div>
      <button onClick={() => { setQuery(''); setOpen(false); setCalendar(false); }} aria-label="Close search"><IoClose /></button>
      <button onClick={() => setCalendar(!calendar)} aria-label="Jump to date"><IoCalendarOutline /></button>
    </div>
    {open && calendar && <div className="conversation-calendar"><SearchCalendar language={language} onSelect={async (date) => {
      try {
        const { data } = await api.get(`/messages/${conversation.id}`, { params: { after: date.toISOString(), limit: 1 } });
        if (data[0]) { onResult({ conversationId: conversation.id, messageId: data[0].id, createdAt: data[0].created_at }); setCalendar(false); setState(''); }
        else setState(language === 'uk' ? 'Після цієї дати повідомлень немає' : 'No messages after this date');
      } catch { setState('Error'); }
    }} />{state && <p>{state}</p>}</div>}
  </div>;
}
