export function messageDayKey(value) {
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return '';
  return `${date.getFullYear()}-${date.getMonth() + 1}-${date.getDate()}`;
}

export function formatChatDate(value, language = 'en', now = new Date()) {
  const key = messageDayKey(value);
  if (!key) return '';
  const labels = {
    uk: ['Сьогодні', 'Вчора'],
    ru: ['Сегодня', 'Вчера'],
    en: ['Today', 'Yesterday'],
  }[language] || ['Today', 'Yesterday'];
  if (key === messageDayKey(now)) return labels[0];
  const yesterday = new Date(now);
  yesterday.setDate(yesterday.getDate() - 1);
  if (key === messageDayKey(yesterday)) return labels[1];
  const date = new Date(value);
  const locale = { uk: 'uk-UA', ru: 'ru-RU', en: 'en-US' }[language] || 'en-US';
  return date.toLocaleDateString(locale, {
    day: 'numeric', month: 'long',
    ...(date.getFullYear() !== now.getFullYear() ? { year: 'numeric' } : {}),
  });
}
