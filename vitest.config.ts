import { defineConfig } from 'vitest/config'

// Unit and integration tests run in plain Node. Component tests opt in to a fake browser with
// `// @vitest-environment jsdom` on their first line. End-to-end tests (tests/e2e) belong to
// Playwright and are deliberately not matched here.
export default defineConfig({
  test: { environment: 'node', include: ['tests/**/*.test.{ts,tsx}'] },
})
