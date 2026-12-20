import { createApp } from 'vue'
import { createPinia } from 'pinia'
import '@fontsource-variable/manrope'
import '@fontsource/big-shoulders-display/700'
import '@fontsource/big-shoulders-display/800'
import '@fontsource/jetbrains-mono/400.css'
import '@fontsource/jetbrains-mono/600.css'
import App from './App.vue'
import OverlayApp from './OverlayApp.vue'
import { OVERLAY_PREFIX } from './lib/casterOverlay'
import { primeActiveSeason } from './composables/useActiveSeason'
import { router } from './router'
import { installErrorReporter } from './lib/errorReporter'
import { vReveal } from './directives/reveal'
import './assets/main.css'

// Stream overlays get a bare, see-through page (see main.css).
const isOverlay = window.location.pathname.startsWith(OVERLAY_PREFIX)
document.documentElement.classList.toggle('stream-overlay', isOverlay)

if (!isOverlay) primeActiveSeason()

const app = createApp(isOverlay ? OverlayApp : App).use(createPinia()).use(router)
app.directive('reveal', vReveal)
installErrorReporter(app, router)
app.mount('#app')
