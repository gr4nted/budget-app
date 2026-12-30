# Pocket security review (Week 9)

Scope: everything in the app as of Week 9. There is no server and no account yet, so the review is mostly about the data on the device, the files the app reads, and the code the browser is allowed to run. Review again before adding Supabase (Weeks 11 to 12).

## What was checked

| Area | Finding | Result |
|---|---|---|
| Injected markup | No `dangerouslySetInnerHTML`, `innerHTML`, `eval`, `new Function` or `document.write` anywhere in `src`. React escapes everything it renders. | Clean |
| Secrets | No keys, tokens or passwords in the code, `index.html` or the service worker. | Clean |
| Network | The app makes no requests of its own. The only `fetch` is the service worker serving files from its own cache and origin. | Clean |
| Browser storage | Data lives in IndexedDB only. No `localStorage`. | Clean |
| Dependencies | `npm audit` should be run by you before each release (the sandbox cannot reach the audit service). | Do on your machine |

## Problems found and fixed

1. **No limits on what could be saved.** A pasted novel as a description, an amount of 10^15 sen, or the year 9999 would be stored and then break layouts or the arithmetic. Now: amounts up to RM10,000,000, names up to 100 characters, categories up to 50, descriptions up to 300, dates from 2000 to 2100, and text is trimmed. The limits are in `src/types/schemas.ts`, so every route into the database (forms, import, setup) shares them.
2. **A backup file was trusted too easily.** An edited or damaged backup could contain duplicate ids, transactions pointing at an account that does not exist, or a wrong time zone. Import now validates everything before it touches the database and refuses the whole file on the first problem, so a bad file can never leave a half-restored database.
3. **Restore and erase were one tap from losing everything.** Both now download a safety copy (`pocket-before-restore-DATE.json`, `pocket-before-erase-DATE.json`) before changing anything.
4. **Oversized or non-JSON files.** Import refuses files over 25 MB and explains when a file is not JSON or not a Pocket backup, naming the field that failed.
5. **No script restrictions.** The production build now carries a Content Security Policy: scripts, fonts, images, connections, workers and the manifest may only come from the app's own origin, and plugins (`object-src`) are off. An injected inline script is blocked (tested in a real browser). Inline styles stay allowed because Tailwind and Recharts set style attributes.
6. **Referrer leakage.** `no-referrer` is set so the page address is never sent anywhere.
7. **Old caches.** The service worker now deletes caches from the earlier app name, so a renamed release never serves stale files.

## Known limits (accepted for now)

- **IndexedDB is not encrypted.** Anyone who can use your unlocked browser profile can read the data. Pocket is a personal device app; if you share a computer, use a separate browser profile. Encrypting with a passphrase is possible later but means losing the data if the passphrase is lost.
- **Backups are plain JSON.** Keep them somewhere private.
- **The CSP is a meta tag.** Browsers apply it, but a meta tag cannot set `frame-ancestors`. When there is a server (or a host that lets you set headers), move the policy into a real `Content-Security-Policy` header and add `frame-ancestors 'none'`.
- **Clearing site data deletes everything.** That is how browsers work. Export a backup regularly; Settings shows the date of the last one.
- **A bill marked paid stays paid** if its payment transaction is later deleted. Not a security issue, but the balance and the bill list can then disagree.

## Data recovery

- Export from Settings creates `pocket-backup-DATE.json`.
- If the database is ever empty or damaged, the setup screen has "Restore from backup".
- Backups from the first release carry the id `budget-app` and still restore. That id is deliberately unchanged by the rename.

## Before adding Supabase

- Add the project URL to `connect-src` in the CSP (`vite.config.ts`) and nothing else.
- Use only the public anon key in the app, with row level security on every table. Never ship the service role key.
- Decide what happens when the cloud copy and the local copy disagree before writing sync code.

## Week 11: cloud accounts (added)

- **Nobody writes to the table directly.** `records` has Row Level Security that lets a signed-in person read only their own rows, and all writes go through `push_records()`, which sets the owner from the sign-in itself, so an app bug or a tampered client cannot write into someone else's data. Both are covered by tests that run the real SQL in Postgres (`tests/sql`).
- **Limits on the server too.** Only the ten known kinds of record, ids up to 100 characters, records up to 20 KB, batches up to 500. A device clock set far in the future cannot win every conflict, because edit times are capped at the server's time.
- **Only the public key is in the app.** The anon key is designed to be public. The service_role key must never be added.
- **Sign-in tokens live in local storage.** That is how the Supabase library works in a browser, and it means a script injection would expose them. The Content Security Policy is the defence, and the Supabase address is the only extra place it allows connections to.
- **Account existence is not revealed.** Sign-in, sign-up and reset messages are worded so they do not say whether an email has an account.
- **The password is never stored by Pocket.** Supabase Auth handles hashing and email links.

## Week 12: sync (added)

- **The cloud is untrusted input.** Every record downloaded is validated with the same schemas as anything typed in, and its id must match its row. Records that fail are skipped and counted (tested with negative, huge, mis-labelled and non-object records).
- **No direct table writes.** Uploads go through `push_records()`, which refuses an older edit than the one stored, so a device that was offline cannot overwrite newer work.
- **Failure never loses local data.** Replacing this device's budget with the cloud copy first checks the cloud is reachable and downloads a backup; if the connection drops afterwards, the next round finishes the download.
- **Errors shown to people are generic.** Database messages are not put on screen.
- **Not encrypted end to end.** The cloud holds readable records (see docs/cloud-setup.md).
- **Tombstones are kept forever.** They are tiny. If the table ever grows large, old tombstones can be purged once every device has synced past them.
