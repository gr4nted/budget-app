import { createHash } from 'node:crypto'
import { readdirSync, readFileSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import react from '@vitejs/plugin-react'
import tailwindcss from '@tailwindcss/vite'
import type { Plugin } from 'vite'
import { defineConfig } from 'vitest/config'
import { isPrecacheable, renderServiceWorker, SW_FILE } from './src/pwa/swBuild.js'

/** Every file under a folder, as paths relative to it with forward slashes. */
function listFiles(root: string, folder = ''): string[] {
  return readdirSync(join(root, folder), { withFileTypes: true }).flatMap((entry) => {
    const path = folder === '' ? entry.name : `${folder}/${entry.name}`
    return entry.isDirectory() ? listFiles(root, path) : [path]
  })
}

/**
 * After a build, lists every output file inside public/sw.js so the whole app is cached for
 * offline use. The version is a hash of the contents, so any change makes browsers install the
 * new worker and clear the old cache.
 */
function offlineServiceWorker(): Plugin {
  let outDir = ''
  return {
    name: 'budget-offline-service-worker',
    apply: 'build',
    configResolved(config) {
      outDir = join(config.root, config.build.outDir)
    },
    closeBundle() {
      const files = listFiles(outDir).filter(isPrecacheable)
      if (!files.includes('index.html')) throw new Error('Offline cache: index.html is missing from the build.')
      const hash = createHash('sha256')
      for (const file of [...files].sort()) {
        hash.update(file)
        hash.update(readFileSync(join(outDir, file)))
      }
      const swPath = join(outDir, SW_FILE)
      writeFileSync(swPath, renderServiceWorker(readFileSync(swPath, 'utf8'), files, hash.digest('hex').slice(0, 12)))
    },
  }
}

export default defineConfig({
  // Relative paths, so the built app works from any folder or address.
  base: './',
  plugins: [react(), tailwindcss(), offlineServiceWorker()],
  test: {
    environment: 'node', // the engine is plain TypeScript, so no browser is needed
    include: ['tests/**/*.test.ts'],
  },
})
