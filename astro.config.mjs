// @ts-check
import { createHash } from 'node:crypto';
import { readFileSync, writeFileSync } from 'node:fs';
import { defineConfig } from 'astro/config';

// The overlay page carries a fingerprint of itself, so the OBS widgets can tell that a deploy changed them and
// reload by themselves (src/scripts/self-update.ts). Its script names are hashed, so any code change shows in it.
const overlayVersion = {
  name: 'overlay-version',
  hooks: {
    /** @param {{ dir: URL }} o */
    'astro:build:done': ({ dir }) => {
      const page = new URL('overlay/index.html', dir);
      const html = readFileSync(page, 'utf8');
      if (!html.includes('__OVERLAY_VERSION__')) throw new Error('overlay page without its version tag');
      writeFileSync(page, html.replace('__OVERLAY_VERSION__', createHash('sha256').update(html).digest('hex').slice(0, 12)));
    },
  },
};

// Cloudflare: `npm run deploy` passes SITE_URL (canonical/OG links). The base
// is "/". Locally both fall back to the root.
export default defineConfig({
  site: process.env.SITE_URL || 'http://localhost:4321',
  base: process.env.BASE_PATH || '/',
  trailingSlash: 'ignore',
  output: 'static',
  integrations: [overlayVersion],
  // Inline the CSS (≈14 KB gzipped): no extra round trips before the first paint.
  build: { inlineStylesheets: 'always' },
});
