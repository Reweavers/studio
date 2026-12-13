import { defineConfig } from 'vitest/config'

// NOTE: Studio-owned. The Worker test is this one file: each test file
// deploys the stack, so a second would deploy the same stage at once. A
// project's own Worker tests go in test/worker.project.ts, which it runs.
export default defineConfig({
  test: {
    include: ['test/worker.test.ts'],
    environment: 'node',
    testTimeout: 120_000,
    hookTimeout: 120_000,
  },
})
