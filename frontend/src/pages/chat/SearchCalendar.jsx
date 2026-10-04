import { useState } from 'react';
export default function SearchCalendar({ language, onSelect }) {
  const [month, setMonth] = useState(() => new Date(new Date().getFullYear(), new Date().getMonth(), 1));
  const locale = language === 'uk' ? 'uk-UA' : language === 'ru' ? 'ru-RU' : 'en-US';
  const first = (month.getDay() + 6) % 7;
  const days = new Date(month.getFullYear(), month.getMonth() + 1, 0).getDate();
  return <div className="search-calendar-grid">
    <header><button onClick={() => setMonth(new Date(month.getFullYear(), month.getMonth() - 1, 1))}>‹</button><strong>{month.toLocaleDateString(locale, { month: 'long', year: 'numeric' })}</strong><button onClick={() => setMonth(new Date(month.getFullYear(), month.getMonth() + 1, 1))}>›</button></header>
    <div>{Array.from({ length: 7 }, (_, index) => <small key={index}>{new Date(2024, 0, 1 + index).toLocaleDateString(locale, { weekday: 'short' })}</small>)}
    {Array.from({ length: first }, (_, index) => <span key={`empty-${index}`} />)}
    {Array.from({ length: days }, (_, index) => <button key={index} onClick={() => onSelect(new Date(month.getFullYear(), month.getMonth(), index + 1))}>{index + 1}</button>)}</div>
  </div>;
}
