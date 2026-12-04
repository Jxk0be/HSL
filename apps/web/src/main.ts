import { createApp } from 'vue'
import { createPinia } from 'pinia'
import '@fontsource-variable/manrope'
import '@fontsource/big-shoulders-display/700'
import '@fontsource/big-shoulders-display/800'
import '@fontsource/jetbrains-mono/400.css'
import '@fontsource/jetbrains-mono/600.css'
import App from './App.vue'
import { router } from './router'
import { installErrorReporter } from './lib/errorReporter'
import { vReveal } from './directives/reveal'
import './assets/main.css'

const app = createApp(App).use(createPinia()).use(router)
app.directive('reveal', vReveal)
installErrorReporter(app, router)
app.mount('#app')
