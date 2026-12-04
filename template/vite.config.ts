import { defineConfig } from 'vite'

import { DevToolsVite } from '@effect/ui-devtools/node'
import tailwindcss from '@tailwindcss/vite'

export default defineConfig({
  plugins: [tailwindcss(), DevToolsVite.plugin()],
  optimizeDeps: {
    entries: ['src/main.ts'],
  },
})
