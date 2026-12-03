import react from '@vitejs/plugin-react'
import { defineConfig } from 'vite'
import { VitePWA } from 'vite-plugin-pwa'

export default defineConfig({
  plugins: [
    react(),
    VitePWA({
      registerType: 'autoUpdate',
      includeAssets: ['favicon.svg', 'logo/app-icon.png'],
      manifest: {
        name: 'PYJAMA PARTY',
        short_name: 'Pyjama',
        description: 'Play together. Laugh together.',
        theme_color: '#241B35',
        background_color: '#FAF8FC',
        display: 'standalone',
        start_url: '/',
        icons: [
          {
            src: '/logo/app-icon.png',
            sizes: '1024x1024',
            type: 'image/png',
            purpose: 'any maskable',
          },
        ],
      },
    }),
  ],
})
