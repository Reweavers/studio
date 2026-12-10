import { defineConfig } from 'vitest/config'

export default defineConfig({
  test: {
    include: ['src/**/*.{test,spec}.ts'],
    environment: 'happy-dom',
    coverage: {
      provider: 'v8',
      include: ['src/**/*.ts'],
      exclude: ['src/**/*.{test,spec}.ts'],
      // lcovonly writes coverage/lcov.info: the line coverage automated
      // review reports for the lines a PR changes.
      reporter: ['text', 'json-summary', 'html', 'lcovonly'],
    },
  },
})
