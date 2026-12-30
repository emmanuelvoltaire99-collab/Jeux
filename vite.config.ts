import react from '@vitejs/plugin-react'
import { defineConfig } from 'vite'
import { VitePWA } from 'vite-plugin-pwa'

export default defineConfig({
  build: {
    // Les images restent des fichiers à part, chargées seulement quand elles s'affichent (et gardées
    // ensuite par le service worker) : intégrées au code, elles alourdiraient le premier chargement.
    assetsInlineLimit: 0,
  },
  plugins: [
    react(),
    VitePWA({
      registerType: 'autoUpdate',
      // L'icône d'installation (47 Ko) n'est téléchargée que si le joueur installe l'application.
      includeManifestIcons: false,
      includeAssets: ['logo/favicon-64.png', 'logo/apple-touch-icon.png'],
      workbox: {
        // Coquille de l'application (HTML, JS, CSS) gardée sur le téléphone : le site se rouvre sans
        // réseau. Le dictionnaire anglais n'est téléchargé que par ceux qui l'utilisent.
        globPatterns: ['**/*.{js,css,html}'],
        globIgnores: ['**/en-*.js'],
        navigateFallback: 'index.html',
        navigateFallbackDenylist: [/^\/google[\w]+\.html$/, /\.(xml|txt|jpg)$/],
        runtimeCaching: [
          {
            // Images des jeux et icônes : téléchargées une fois, à la demande, puis lues localement.
            urlPattern: ({ request, sameOrigin }) => sameOrigin && request.destination === 'image',
            handler: 'CacheFirst',
            options: {
              cacheName: 'pyjama-images',
              expiration: { maxEntries: 80, maxAgeSeconds: 60 * 24 * 60 * 60 },
            },
          },
          {
            // Fichiers de code chargés à la demande et non préchargés (dictionnaire anglais).
            urlPattern: ({ url, sameOrigin }) => sameOrigin && url.pathname.startsWith('/assets/') && url.pathname.endsWith('.js'),
            handler: 'CacheFirst',
            options: {
              cacheName: 'pyjama-code',
              expiration: { maxEntries: 20, maxAgeSeconds: 60 * 24 * 60 * 60 },
            },
          },
        ],
        // Les appels à Supabase (autre domaine) ne passent jamais par ce cache : rien de privé n'y est gardé.
      },
      manifest: {
        name: 'PYJAMA PARTY',
        short_name: 'Pyjama',
        description: 'Play together. Laugh together.',
        theme_color: '#292238',
        background_color: '#f8f6f2',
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
