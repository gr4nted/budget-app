/**
 * Build-time helpers for the service worker. vite.config.ts calls these after a build to fill the
 * list of files to cache into public/sw.js. They are plain functions so they can be tested.
 */

export const SW_FILE = 'sw.js'

const VERSION_TOKEN = "'__VERSION__'"
const PRECACHE_TOKEN = '/*__PRECACHE__*/[]'

/** Paths are relative to the build folder, with forward slashes. */
export function isPrecacheable(path: string): boolean {
  if (path === SW_FILE) return false // the worker is never cached by itself
  if (path.endsWith('.map')) return false // source maps are only for developers
  return !path.split('/').some((part) => part.startsWith('.')) // .DS_Store, .vite/ and the like
}

/** Puts the file list and version into the worker's source. Throws if the template has changed shape. */
export function renderServiceWorker(template: string, files: string[], version: string): string {
  if (!template.includes(VERSION_TOKEN) || !template.includes(PRECACHE_TOKEN)) {
    throw new Error('public/sw.js is missing its __VERSION__ or __PRECACHE__ placeholder.')
  }
  const list = [...new Set(files)].sort()
  return template
    .replace(VERSION_TOKEN, () => JSON.stringify(version))
    .replace(PRECACHE_TOKEN, () => JSON.stringify(list, null, 2))
}
