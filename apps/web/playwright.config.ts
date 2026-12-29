import { defineConfig } from '@playwright/test';

const baseURL = 'http://127.0.0.1:3217';

export default defineConfig({
  testDir: './e2e',
  use: {
    baseURL,
    channel: process.env.PLAYWRIGHT_CHANNEL || undefined,
    screenshot: 'only-on-failure',
  },
  projects: [
    { name: 'desktop', use: { viewport: { width: 1366, height: 940 } } },
    { name: 'mobile', use: { viewport: { width: 360, height: 800 }, hasTouch: true } },
  ],
  webServer: [
    ...(process.env.TEST_WORKER === '1' ? [{
      command: 'node --import tsx test/platform.ts --serve',
      cwd: '../api',
      url: 'http://127.0.0.1:55331/',
      reuseExistingServer: false,
    }] : []),
    {
      command: 'node node_modules/next/dist/bin/next start --hostname 127.0.0.1 --port 3217',
      url: baseURL,
      reuseExistingServer: false,
    },
  ],
});
