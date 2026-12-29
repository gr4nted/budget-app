# Testing Pocket

Three layers, each catching a different kind of mistake.

| Layer | Folder | Runs in | Catches | Command |
|---|---|---|---|---|
| Unit | `tests/unit` | Node | wrong maths in the engine, validation rules | `npm test` |
| Integration | `tests/integration` | Node + fake IndexedDB | wrong saving, loading, import and export | `npm test` |
| Regression | `tests/regression` | Node | any accidental change to the money rules (hand-checked golden month) | `npm test` |
| Component | `tests/component` | jsdom (fake browser) | forms and screens that do the wrong thing when used | `npm test` |
| End to end | `tests/e2e` | Real Chrome on the production build | things only a real browser shows: reload, offline, downloads, midnight | `npm run e2e` |

## Everyday commands

- `npm test` runs everything except end to end (about 10 seconds).
- `npm run e2e` builds the app, serves it, and drives it in Chrome. First time only: `npx playwright install chromium`.
- `npm run e2e:ui` opens Playwright's viewer, which lets you step through a test and see the page at each action.
- `npm run check` is the full gate before a release: types, tests, build, end to end.
- Coverage (optional): `npm i -D @vitest/coverage-v8`, then `npx vitest run --coverage`.

## Rules for writing tests here

- Work out the expected number by hand first, then write it into the test. Never paste in what the code printed.
- Money is always integer sen in tests, so `3_333` not `33.33`.
- Component and end-to-end tests find things the way a person would (by label, button name and visible text), not by CSS class. Renaming a class must not break a test; renaming a button should.
- The clock is always injected. Unit tests pass `todayLocal`; end-to-end tests use Playwright's `page.clock`.
- When the golden-month test fails, decide first whether the change was meant. If it was, update the numbers and the rule in `docs/financial-rules.md` in the same commit.
