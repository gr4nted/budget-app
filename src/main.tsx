import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import '@fontsource-variable/dm-sans'
import './index.css'
import App from './app/App'
import { useAuthStore } from './cloud/authStore'
import { initPwa } from './pwa/register'
import { wireCloudSync } from './sync/wire'

initPwa()
wireCloudSync()
void useAuthStore.getState().init()

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <App />
  </StrictMode>,
)
