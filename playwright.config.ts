import { defineConfig, devices } from '@playwright/test'

/**
 * End-to-end tests drive the real production build in a real browser.
 *
 *   npm run e2e            run them headless
 *   npm run e2e:ui         pick and watch tests in Playwright's UI
 *
 * First time only:  npx playwright install chromium
 * To use an already installed Chrome instead:  PW_CHROME=/path/to/chrome npm run e2e
 */
const chrome = process.env.PW_CHROME

export default defineConfig({
  testDir: 'tests/e2e',
  testMatch: '**/*.spec.ts',
  fullyParallel: true,
  forbidOnly: !!process.env.CI,
  retries: process.env.CI ? 1 : 0,
  reporter: [['list']],
  use: {
    baseURL: 'http://localhost:4173',
    // Pocket's day boundaries are Malaysian, so the browser is too.
    timezoneId: 'Asia/Kuala_Lumpur',
    viewport: { width: 390, height: 844 },
    acceptDownloads: true,
    trace: 'retain-on-failure',
    launchOptions: chrome ? { executablePath: chrome, args: ['--no-sandbox'] } : {},
  },
  projects: [{ name: 'phone', use: { ...devices['Desktop Chrome'], viewport: { width: 390, height: 844 } } }],
  // The service worker only exists in a production build, so test that and not the dev server.
  webServer: {
    command: 'npx vite build && npx vite preview --port 4173 --strictPort',
    url: 'http://localhost:4173',
    reuseExistingServer: false,
    // The built app is told about a pretend cloud address; tests/e2e/mockSupabase.ts answers for it.
    env: { VITE_SUPABASE_URL: 'https://mock.supabase.co', VITE_SUPABASE_ANON_KEY: 'test-anon-key' },
    timeout: 120_000,
  },
})
