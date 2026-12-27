import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import './index.css'
import App from './App.tsx'
import { getLanguage, loadEnglish } from './i18n'

function render() {
  createRoot(document.getElementById('root')!).render(
    <StrictMode>
      <App />
    </StrictMode>,
  )
}

// En anglais, le dictionnaire arrive avant le premier affichage (sinon, le français s'affiche).
if (getLanguage() === 'en') void loadEnglish().catch(() => undefined).finally(render)
else render()
