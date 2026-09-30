import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import './index.css'
import { BrowserRouter } from 'react-router-dom';
import App from './App.jsx';

const browserColorScheme = window.matchMedia('(prefers-color-scheme: dark)');
const syncBrowserColorScheme = (event = browserColorScheme) => {
  document.body.classList.toggle('dark', event.matches);
};

syncBrowserColorScheme();
browserColorScheme.addEventListener('change', syncBrowserColorScheme);

createRoot(document.getElementById('root')).render(
  <BrowserRouter>
    <App />
  </BrowserRouter>
);
