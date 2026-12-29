import { describe, expect, it } from 'vitest'
import { ZodError, z } from 'zod'
import { isPrecacheable, renderServiceWorker } from '../../src/pwa/swBuild'
import { formatBytes } from '../../src/utils/bytes'
import { errorMessage } from '../../src/utils/errors'

describe('isPrecacheable', () => {
  it('caches the app, its assets, icons and manifest', () => {
    for (const path of ['index.html', 'assets/index-abc.js', 'assets/font.woff2', 'icons/icon-192.png', 'manifest.webmanifest']) {
      expect(isPrecacheable(path)).toBe(true)
    }
  })
  it('leaves out the worker itself, source maps and hidden files', () => {
    for (const path of ['sw.js', 'assets/index-abc.js.map', '.DS_Store', '.vite/manifest.json', 'assets/.hidden']) {
      expect(isPrecacheable(path)).toBe(false)
    }
  })
  it('only excludes the worker at the top level', () => {
    expect(isPrecacheable('assets/sw.js')).toBe(true)
  })
})

describe('renderServiceWorker', () => {
  const template = "const VERSION = '__VERSION__'\nconst PRECACHE = /*__PRECACHE__*/[]\n"

  it('fills in the version and a sorted, de-duplicated file list', () => {
    const out = renderServiceWorker(template, ['index.html', 'assets/b.js', 'assets/a.js', 'index.html'], 'abc123')
    expect(out).toContain('const VERSION = "abc123"')
    expect(out).not.toContain('__')
    const list = JSON.parse(out.slice(out.indexOf('[')).trim()) as string[]
    expect(list).toEqual(['assets/a.js', 'assets/b.js', 'index.html'])
  })

  it('produces valid JavaScript even for awkward file names', () => {
    const out = renderServiceWorker(template, ['assets/it\'s "odd" $&.js'], 'v')
    const run = new Function(`${out.replace('const ', 'var ').replace('const ', 'var ')}; return PRECACHE`)
    expect(run()).toEqual(['assets/it\'s "odd" $&.js'])
  })

  it('refuses a worker file whose placeholders are gone', () => {
    expect(() => renderServiceWorker("const VERSION = 'x'\nconst PRECACHE = []", [], 'v')).toThrow('placeholder')
    expect(() => renderServiceWorker("const VERSION = '__VERSION__'", [], 'v')).toThrow('placeholder')
  })
})

describe('formatBytes', () => {
  it('uses one decimal under 10 and whole numbers above', () => {
    expect(formatBytes(0)).toBe('0 B')
    expect(formatBytes(512)).toBe('512 B')
    expect(formatBytes(1_536)).toBe('1.5 KB')
    expect(formatBytes(10_240)).toBe('10 KB')
    expect(formatBytes(1_048_576)).toBe('1 MB')
    expect(formatBytes(5.5 * 1_048_576)).toBe('5.5 MB')
    expect(formatBytes(123 * 1_048_576)).toBe('123 MB')
    expect(formatBytes(2 * 1_073_741_824)).toBe('2 GB')
  })
  it('moves up a unit instead of showing 1024 of the one below', () => {
    expect(formatBytes(1_048_000)).toBe('1023 KB') // 1023.4 KB rounds down
    expect(formatBytes(1_048_200)).toBe('1 MB') // 1023.6 KB would round to 1024
  })
  it('copes with nonsense', () => {
    expect(formatBytes(-5)).toBe('0 B')
    expect(formatBytes(Number.NaN)).toBe('0 B')
  })
})

describe('errorMessage', () => {
  const named = (name: string, message = 'raw browser text') => Object.assign(new Error(message), { name })

  it('says so plainly when the device is full', () => {
    expect(errorMessage(named('QuotaExceededError'))).toContain('out of storage space')
    expect(errorMessage(new DOMException('full', 'QuotaExceededError'))).toContain('out of storage space')
  })
  it('finds the cause inside a wrapping error', () => {
    const wrapped = Object.assign(named('AbortError'), { inner: named('QuotaExceededError') })
    expect(errorMessage(wrapped)).toContain('out of storage space')
  })
  it('explains blocked storage, such as private browsing', () => {
    expect(errorMessage(named('OpenFailedError'))).toContain('not letting the app save data')
    expect(errorMessage(named('MissingAPIError'))).toContain('not letting the app save data')
    const opening = Object.assign(named('OpenFailedError'), { inner: named('InvalidStateError') })
    expect(errorMessage(opening)).toContain('not letting the app save data')
  })
  it('tells the person to reload when the browser closed the database', () => {
    expect(errorMessage(named('DatabaseClosedError'))).toContain('Reload')
  })
  it('leaves ordinary messages and validation errors alone', () => {
    expect(errorMessage(new Error('Amount must be more than zero'))).toBe('Amount must be more than zero')
    expect(errorMessage('plain text')).toBe('plain text')
    const zodError = (() => {
      try {
        z.number().min(1, 'Too small').parse(0)
      } catch (e) {
        return e as ZodError
      }
      throw new Error('expected a failure')
    })()
    expect(errorMessage(zodError)).toBe('Too small')
  })
})
