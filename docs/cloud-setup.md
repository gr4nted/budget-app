# Setting up cloud sync (Supabase)

Cloud sync is optional. Pocket works fully without it. Do this once if you want to use more than one device. The free plan is enough.

## 1. Create the project

1. Go to https://supabase.com, sign in, and choose **New project**.
2. Name it `pocket`. Pick a strong database password and save it in a password manager (Pocket never needs it).
3. Region: **Southeast Asia (Singapore)** is closest to Malaysia.
4. Wait a minute or two until the project is ready.

## 2. Create the table and the security rules

1. In the project, open **SQL Editor** and choose **New query**.
2. Open `supabase/migrations/0001_pocket_sync.sql` from this project, copy everything, paste it in, and press **Run**.
3. You should see "Success. No rows returned". Under **Table Editor** there is now a `records` table with a padlock (Row Level Security is on).

Run it only once. If you need to start over, drop the table first (`drop table public.records cascade;`) and run the file again.

## 3. Sign-in settings

Under **Authentication**:

- **Sign In / Providers > Email**: keep it on. Keep **Confirm email** on, so nobody can sign up with an address that is not theirs. Set the minimum password length to **8**.
- **URL Configuration**: set **Site URL** to the address where you will use Pocket (for testing: `http://localhost:4173`). Add every address you use under **Redirect URLs**, for example `http://localhost:4173/**`, `http://localhost:5173/**` and your real address once you host the app. Email links only work for addresses listed here.

Email links (confirm account, reset password) use a one-time code that is checked by the browser that asked for it. Open the link in the **same browser** you signed up or requested the reset in.

The built-in email sender is limited to a few emails an hour. That is plenty for personal use.

## 4. Give the app the two public values

In **Project Settings > API** copy:

- **Project URL**, like `https://abcdxyz.supabase.co`
- The **anon** key (newer dashboards call it the **publishable** key). This one is safe to put in the app because the Row Level Security rules protect the data.

Never put the **service_role** (secret) key in Pocket. It bypasses every rule.

Create a file called `.env.local` in the project root (see `.env.example`):

```
VITE_SUPABASE_URL=https://abcdxyz.supabase.co
VITE_SUPABASE_ANON_KEY=your-anon-key
```

The values are read when the app is built or when the dev server starts, so restart `npm run dev`, or run `npm run build` again. The build also adds the Supabase address (and nothing else) to the Content Security Policy.

## 5. Check it works

Open Pocket, go to **Settings > Cloud sync**, create an account, open the email link in the same browser, then sign in. Under **Authentication > Users** in Supabase you will see your account.

## What the cloud can and cannot see

- It stores your records (transactions, bills, budgets, goals) as JSON next to your account. It is encrypted on disk and in transit, but Supabase staff and anyone with your Supabase dashboard login could read it. Pocket does not end-to-end encrypt it.
- Sign-in tokens are kept in your browser's local storage by the Supabase library. The Content Security Policy blocks injected scripts, which is the main defence.
