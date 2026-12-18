# Shared Price Deviation Dashboard

A separate, shareable version of `dashboard.html` for an internal audience. Viewers open the dashboard and see live rates without needing a Graph API key or Bank of Thailand (BOT) API token, because the dashboard uses yours from the server side.

The original `dashboard.html` on GitHub Pages is unchanged and still works with your own keys.

**Setting it up in new accounts, or rebuilding it?** Start with [First-time setup](#first-time-setup-new-accounts-or-rebuilding-from-scratch).

## How it works

```mermaid
flowchart LR
    V[Viewer's browser] -->|personal link| W[Cloudflare Worker<br/>holds Graph key + BOT token]
    W -->|cached 3 min| G[Uniswap v4 subgraph]
    W -->|cached 3 h| B[Bank of Thailand exchange-rate API]
```

- **One Cloudflare Worker** serves the page (`public/index.html`) and one JSON endpoint, `/api/rates`. Your Graph key and BOT token are stored as Worker secrets and never reach a browser.
- **The Worker checks every request** before serving anything, and refuses everything until a sign-in mode is set up. There are two modes (set `AUTH_MODE` in `wrangler.toml`):
  - **`link` (default): personal links.** Each person or team gets their own link. You can turn any one off without affecting the others. No sign-in, no admin approval.
  - **`access`: emailed one-time code** through Cloudflare Access. Viewers type their work email and get a code. Only addresses you allow can get in.
- **Shared cache:** pool prices are fetched at most every 3 minutes and Bank Rates every 3 hours, whatever the number of viewers. With 50 people watching, API usage is the same as for one. The exception is **Refresh now**, which fetches fresh pool data (see [Recent trades](#recent-trades-live-rates)).
- **Same calculation as `dashboard.html`:** deviation thresholds (red > 4%, yellow > 2%), Bank Rate selection, pool fallback and THBT orientation are unchanged.

### Which mode to choose

| | Personal links (`link`) | Emailed code (`access`) |
|---|---|---|
| What viewers do | Click the link once; the browser remembers it | Enter work email, then a code (about once a day) |
| Who can get in | Anyone holding a link | Only email addresses you allow |
| If a link or email is forwarded | The recipient gets in, until you turn that link off | Codes go only to the allowed inbox |
| Turning someone off | Remove their line from `VIEWER_LINKS` | Remove them from the Access policy |
| Setup | About 15 minutes, all in this Worker | About 30 minutes, plus Cloudflare Zero Trust |

Personal links are the quickest. If the dashboard should only ever be seen by named colleagues, the emailed code is stricter.

## Files

| File | Purpose |
|---|---|
| `src/worker.js` | Sign-in checks, data fetching, caching and the deviation calculation |
| `public/index.html` | The Live rates page (no settings or keys) |
| `public/history.html` | The Price history page |
| `public/theme.css` | Shared orange theme for both pages |
| `src/history.js` | 6-hourly capture, 90-day backfill, Bank Rate history, alerts (Google Chat, Telegram) and the history API |
| `public/history.html`, `public/deviation.html` | Price history and Deviation history pages (shared code in `history-page.js` and `history.css`) |
| `scripts/telegram-setup.mjs` | Finds your Telegram channel's chat ID and sends a test message |
| `supabase/migrations/` | The Supabase tables, for reference (already applied) |
| `scripts/new-link.mjs` | Creates a personal link (link mode) |
| `wrangler.toml` | Worker configuration |

## First-time setup (new accounts, or rebuilding from scratch)

Use this checklist to set the dashboard up in new accounts, or to rebuild it after deleting the old one. It takes about an hour, mostly waiting for sign-ups. Each step links to the detailed section further down.

Nothing needs carrying over from an old setup. The 90 days of price history are rebuilt from the Uniswap subgraph and the Bank Rates from the Bank of Thailand API the first time someone opens a history page.

### What you need

| Account / key | Where to get it | Used for |
|---|---|---|
| GitHub account with a copy of this repo | Fork `jamesliew-abc/uniswap-lp-price`, or push it to a new repo | Cloudflare deploys from it |
| Cloudflare account (free) | dash.cloudflare.com | Hosting the dashboard, schedules, cache |
| Supabase account (free) | supabase.com | Storing price and Bank Rate history |
| The Graph API key | [The Graph Studio](https://thegraph.com/studio/apikeys/) → API Keys | Uniswap pool prices |
| Bank of Thailand API token | The token you already use in the original dashboard works. For a new one, register on the Bank of Thailand's API portal (search "BOT API Portal") and subscribe to the exchange-rate statistics API. The dashboard calls `gateway.api.bot.or.th` | Bank Rates |
| Google Chat space *(optional)* | A space you manage | Alerts |
| Telegram bot and channel *(optional)* | @BotFather in Telegram | Alerts |

### Steps

1. **Supabase: create the database.**
   1. In Supabase, create a new project (any name; a region near Thailand such as Singapore or Tokyo). Note the database password somewhere safe; the dashboard doesn't need it.
   2. Open **SQL Editor → New query**, paste the contents of [`supabase/migrations/20261015000000_create_thbt_price_marks.sql`](supabase/migrations/20261015000000_create_thbt_price_marks.sql), and click **Run**. Do the same for [`supabase/migrations/20261015070000_create_thbt_bank_rates.sql`](supabase/migrations/20261015070000_create_thbt_bank_rates.sql). ("Success. No rows returned" is what you want.)
   3. Under **Project Settings → API Keys**, note the **Project URL** (`https://<project-ref>.supabase.co`), then create a **Secret key** (`sb_secret_…`) and copy it.

2. **Cloudflare: create the cache.** **Storage & Databases → Workers KV → Create**, name it `RATES_CACHE`, and copy its **ID**.

3. **Edit `wrangler.toml`** in your copy of the repo and commit to `main`:

   | Setting | Set it to |
   |---|---|
   | `name` | The Worker name you'll use in step 4. It's also the first part of the address, `https://<name>.<your-subdomain>.workers.dev` |
   | `SUPABASE_URL` | The Project URL from step 1.3 |
   | `id` under `[[kv_namespaces]]` | The KV ID from step 2 |
   | `AUTH_MODE` | `"link"` for personal links (the default), or `"access"` for an emailed code ([4B](#4b-emailed-one-time-code-auth_mode--access)) |
   | `DASHBOARD_URL` | Leave empty for now; fill it in at step 9 |

4. **Cloudflare: deploy.** **Workers & Pages → Create → Import a repository**, connect GitHub if asked, pick your copy of the repo, set the **project name** to the same `name` as in `wrangler.toml`, and under **Advanced settings** set the **root directory** to `shared-dashboard`. Deploy. Every push to `main` redeploys it from now on.
   - Cloudflare's free plan allows **5 scheduled jobs (cron triggers) per account**, and this Worker uses 3. If the account already has other scheduled Workers, the deploy fails with a cron limit error.

5. **Add the secrets.** Worker → **Settings → Variables and Secrets → Add**, type **Secret** for each:

   | Secret | Value | Needed? |
   |---|---|---|
   | `GRAPH_API_KEY` | The Graph API key | Yes |
   | `BOT_API_TOKEN` | Bank of Thailand API token | Yes |
   | `SUPABASE_SECRET_KEY` | Supabase secret key from step 1.3 | Yes |
   | `VIEWER_LINKS` | One `name:token` line per person ([4A](#4a-personal-links-auth_mode--link-the-default)) | Link mode |
   | `GOOGLE_CHAT_WEBHOOK_URL` | The space's webhook URL ([Setup](#setup-1)) | Optional |
   | `TELEGRAM_BOT_TOKEN` | Bot token from @BotFather ([Telegram alerts](#telegram-alerts)) | Optional |
   | `TELEGRAM_CHAT_ID` | The channel's ID, e.g. `-1001234567890` | Optional |

   Use the **Secret** type, not **Text**: text variables are wiped by the next deploy, secrets aren't. Adding or changing a secret takes effect within seconds, with no redeploy.

6. **Create your link** (link mode). Generate a token as in [4A](#4a-personal-links-auth_mode--link-the-default) (or use any 32 random letters and digits), add `YourName:<token>` to `VIEWER_LINKS`, and open `https://<name>.<your-subdomain>.workers.dev/?k=<token>`. The Worker's address is on its **Overview** page.

7. **Load the history.** Open **Price history** or **Deviation history** once. It fills in the last 90 days of prices and Bank Rates by itself in about a minute, and the page updates when it's done.

8. **Set up alerts** *(optional)*: Google Chat ([Setup](#setup-1), step 2) and/or Telegram ([Telegram alerts](#telegram-alerts)). Press **Send alert** on Live rates to check each channel receives it.

9. **Finish:** put the dashboard address in `DASHBOARD_URL` in `wrangler.toml` (so alerts link back to it) and commit. Then send colleagues their links.

**Check it worked**

- [ ] Live rates shows all five pairs with a Bank Rate and deviation.
- [ ] Price history and Deviation history show 7 days of captures with no "still missing" message.
- [ ] **Send alert** reports "Sent to Google Chat and Telegram" (or whichever you set up).
- [ ] The next 6-hour capture (18:00, 00:00, 06:00 or 12:00 Bangkok time) posts an alert, and the Worker's **Logs** show a `scheduled capture` line.

### Removing the old setup

Do this only once the new one works.

- **Cloudflare:** delete the old Worker (**Settings → Delete**) and its `RATES_CACHE` KV namespace.
- **Supabase:** delete the old project (**Project Settings → General → Delete project**), or pause it. Optionally download the tables first (**Table Editor → Export to CSV**). The new setup rebuilds the last 90 days by itself, so you'd only need that export for anything older.
- **Telegram:** you can reuse the same bot and channel; just put the same two secrets in the new Worker. To retire the bot instead, send `/deletebot` to @BotFather. If the token was ever exposed, send `/revoke` for a new one.
- **Google Chat:** reuse the same webhook URL, or remove it from the space (space name → **Apps & integrations** → the webhook → **Remove**).
- **Links:** the new Worker has a new address, so everyone needs a new link. Old links stop working when the old Worker is deleted.
- **Deviation alerts** start fresh in the new setup, so you may get one "now over 2%" alert for any pair that's already out of range.

## Setup

The detailed steps behind the checklist above.

### 1. Deploy the Worker from this repo

1. In the Cloudflare dashboard, go to **Workers & Pages → Create → Import a repository**.
2. Pick `jamesliew-abc/uniswap-lp-price` (or your copy), set the project name to match `name` in `wrangler.toml` (currently `uniswap-lp-price`), and under **Advanced settings** set the **root directory** to `shared-dashboard`.
3. Deploy. Every push to `main` redeploys it.

Prefer the command line? From this folder: `npx wrangler login`, then `npx wrangler deploy`.

### 2. Add your keys as secrets

Worker → **Settings → Variables and Secrets → Add**, type **Secret**:

| Name | Value |
|---|---|
| `GRAPH_API_KEY` | Your The Graph API key |
| `BOT_API_TOKEN` | Your BOT API token, exactly as you paste it into the current dashboard |

Secrets survive redeploys. You don't need the BOT proxy Worker for this version; this Worker calls BOT directly.

### 3. Shared cache

Already set up: `wrangler.toml` points at the `RATES_CACHE` KV namespace.

### 4A. Personal links (`AUTH_MODE = "link"`, the default)

1. Create a link for each person or team. From this folder, with Node installed:

   ```
   node scripts/new-link.mjs "Somchai (Treasury)" https://uniswap-lp-price.<your-subdomain>.workers.dev
   ```

   It prints a line such as `Somchai (Treasury):_qToF7SVCQt9ZlsHbS4tA6BOhIbII3dz` and the matching link. No Node? Any password generator works: use 32 random letters and digits as the token.
2. Add a secret called **`VIEWER_LINKS`** holding one `name:token` line per person, for example:

   ```
   Somchai (Treasury):_qToF7SVCQt9ZlsHbS4tA6BOhIbII3dz
   Ops team:Xw3k9...
   ```

   Names can't contain `:` or `,`. Tokens shorter than 24 characters are ignored.
3. Send each person their link privately, for example in a direct message rather than a group channel.

The first time someone opens their link, the dashboard remembers it in their browser and removes it from the address bar. After that, the plain dashboard URL works for them. The header shows the name from their line ("Signed in as Somchai (Treasury)").

### 4B. Emailed one-time code (`AUTH_MODE = "access"`)

This uses Cloudflare Access with its built-in one-time PIN. It doesn't need Google Workspace or any admin approval: Cloudflare emails each viewer a code.

1. Open **Zero Trust** in the Cloudflare dashboard. The first time, it asks you to choose a team name, which gives you a team domain such as `yourteam.cloudflareaccess.com`. The Free plan covers up to 50 users, though Cloudflare may ask for a payment card when you activate it.
2. Worker → **Settings → Domains & Routes**. Next to `workers.dev`, choose **Enable Cloudflare Access**. Copy the **AUD tag** and **team domain** the dialog shows.
3. Choose **Manage Cloudflare Access** and edit the application:
   - **Policy:** Allow, Include **Emails ending in** `@yourcompany.com`, or **Emails** to list specific people.
   - **Login methods:** One-time PIN.
4. Set these in `wrangler.toml` and commit:

   ```toml
   AUTH_MODE = "access"
   ACCESS_TEAM_DOMAIN = "yourteam.cloudflareaccess.com"
   ACCESS_AUD = "the AUD tag you copied"
   ALLOWED_EMAIL_DOMAIN = "yourcompany.com"
   ```

   Set these in `wrangler.toml`, not in the dashboard: each deploy replaces dashboard values with what's in this file. None of them are secret.

If your company's email filter holds the code emails, ask IT to allow mail from `noreply@notify.cloudflare.com`.

### 5. Check it

- **Links:** open your own link in a private window and confirm you see live rates. Then change one character of the token and confirm you get "This link isn't valid".
- **Emailed code:** open the `workers.dev` URL in a private window, enter your work email, and confirm the code arrives and the dashboard loads. Then try a personal address and confirm Access blocks it.

## Rebalance column (Live rates)

For each pair, **Rebalance** shows the single swap in that pool that would move its rate to the Bank Rate right now. It's worded around the swap UI, where you enter the amount of the token you pay with (the source field):

- **Sell X THBT** (≈ Y token out) when the pool rate is below the Bank Rate. For example, THBT/USDC at 32.9613 against a Bank Rate of 33.7223 means selling THBT for USDC until the rate reaches 33.7223.
- **Buy THBT with X token** (≈ Y THBT out) when the pool rate is above it.

How it's worked out (`src/rebalance.js`):

- Uniswap v4 pools use concentrated liquidity, so the Worker reads each pool's current price, active liquidity, fee and every liquidity range edge (initialised ticks) from the subgraph. It then walks from the current price to the Bank Rate one range at a time, adding up the tokens swapped in each.
- The pool's swap fee is read from the pool and added to the amount paid in. With a 0% fee pool (as the THBT pools are set up), nothing is added and the label says "no pool fee". Pools with a dynamic fee show "dynamic fee not included".
- If there isn't enough liquidity to reach the Bank Rate, it shows the amount that uses up all the liquidity on that side, marked with **+** and "not enough liquidity to reach it".
- It's an estimate for one swap made now: trades by others first, or a pool hook (flagged in the tooltip), would change the real amount.
- It was checked against an independent swap simulation: swapping the computed amount lands exactly on the target price.

## Pegged pairs (THBT / THBK)

THBK (Thai Baht KUB) should trade 1:1 with THBT, so its pool is compared with a fixed **peg of 1.0000** instead of a Bank Rate. It's set in `PAIRS` in `src/worker.js`:

```js
{ symbol: 'THBK', peg: 1, poolId: '0xaae9…434e', fallbackId: null, thresholds: { yellow: 0.5, red: 1, margin: 0.05 } }
```

- `peg` replaces `currency`: no Bank Rate is fetched for it, and the Live rates, history pages and alerts label the reference as "Peg".
- `thresholds` overrides the default 2% / 4% (and the 0.2 pp recovery margin) for that pair only, everywhere: row colours, status pills, the dashed lines on Deviation history, and alerts.
- `fallbackId: null` means the pair has only one pool.
- While the pool has no liquidity at its current price, Live rates shows "no liquidity in range" under the rate and in the Rebalance column.
- Price history for a new pair is backfilled from its first swap; marks before the pool existed are stored as empty. Adding another pair also needs its symbol added to the `thbt_price_marks.symbol` check in Supabase (see `supabase/migrations/20261218070000_allow_thbk_price_marks.sql`).

## Recent trades (Live rates)

Under the rates table, **Recent trades** shows the 10 latest swaps in each pair's current pool, one tab per pool: time (ICT, links to the transaction on BaseScan), Buy/Sell, THBT and token amounts, the price the trade got (THBT per 1 token) and the wallet that signed the transaction.

- **Buy / Sell** is from the trader's side with THBT as the base token: Buy = received THBT, Sell = paid THBT. (The v4 subgraph stores amounts from the pool's side, so a negative THBT amount is a Buy.)
- **Wallet icons:** a robot for the arbitrage bots in `ARB_BOT_WALLETS`, a staff badge for the internal operators in `OPERATOR_WALLETS` (both in `wrangler.toml`, one address per line, any letter case). Edit the list and redeploy to change them. The lists stay on the Worker; the page only gets each trade's tag.
- **API cost:** none extra. The trades come in the same subgraph request as the prices (the `swaps` lookup that already gave "Last swap" now returns 10 rows instead of 1), and switching tabs doesn't fetch anything.

**Refresh now** fetches the latest prices and trades straight away instead of using the 3-minute shared copy, then the button is paused for 30 seconds. The Worker enforces the same 30-second gap, so a scripted request can't fetch more often. Each click is one subgraph query: 10 viewers clicking 30 times a day is about 9,000 a month, against The Graph's free 100,000. Auto-refresh still uses the shared copy.

Fresh pool data from a click is kept in the Worker's memory, but saved to the `RATES_CACHE` KV namespace only if the last save was 3 or more minutes ago. Workers KV's free plan allows 1,000 writes a day and the regular 3-minute refreshes use up to about half of that, so clicks don't add KV writes.

New trades usually reach the subgraph within seconds of the block, occasionally a minute or more.

## Price history, deviation history and alerts

**Bank Rate** throughout the dashboard means the Bank of Thailand's Daily Average Exchange Rate mid rate.

The **Price history** page shows each pair's THBT price at fixed 6-hour marks: **18:00, 00:00, 06:00 and 12:00 Bangkok time**. The day starts at 18:00 because that's when the new Bank Rate is published. It opens on the last 7 days, with quick switches for 1, 2 and 3 days and a custom range of up to 90 days.

The **Deviation history** page uses the same captures and date ranges, but shows each pair's deviation from the Bank Rate at each mark. Dashed lines mark ±2% and ±4%, each card counts how often the pair went over them, and the table and CSV include the Uniswap price and Bank Rate behind every value.

```mermaid
flowchart LR
    C[Cron, just after each mark] --> W[Worker]
    W -->|price after last swap before the mark| G[Uniswap v4 subgraph]
    W -->|store| S[(Supabase<br/>thbt_price_marks)]
    W -->|Bank Rates, daily| B[Bank of Thailand API]
    W -->|alert| GC[Google Chat space]
    W -->|alert| TG[Telegram channel]
    P[Price history page] -->|/api/history| W
    W -->|read| S
```

- **What's stored:** for each mark and pair, the pool price right after the last swap before that time. It uses the same formula as the Live rates page, applied to the swap's recorded price, so live captures and backfilled history match exactly.
- **When:** cron triggers at 1 and 15 minutes past each mark (UTC 11:00, 17:00, 23:00, 05:00). The first run refreshes the stored Bank Rates before capturing. The second run (which only re-fetches Bank Rates when it has work to do) only does anything if the first couldn't capture the mark (for example, the subgraph was still catching up) or held back the 18:00 alert (below).
- **Backfill:** missing marks from the last 90 days are filled in automatically, up to 120 marks a run, by the cron and when someone opens the history page. The first visit fills the full 90 days in about a minute.
- **Which Bank Rate a capture uses:** the rate is published around 18:00 Bangkok time on business days, so each 24-hour cycle starts with the 18:00 capture, and all four captures in it (18:00, 00:00, 06:00, 12:00) use that day's rate. Weekends and holidays use the last business day's rate.
- **The 18:00 alert waits for the new rate.** On weekdays, if that day's Bank Rate isn't out yet at 18:01, the alert is held and sent by the 18:15 run (with the new rate if it has appeared by then; otherwise with the latest one). Each capture alert names the Bank Rate date it used.
- **Live dashboard:** after 18:00 on weekdays it re-checks every 15 minutes (until 21:00) until the new rate appears, instead of waiting for its usual 3-hour refresh. Bank Rates are stored in Supabase (`thbt_bank_rates`) and kept up to date by the cron.
- **Alert:** when a mark is captured, the Worker posts the five prices to every alert channel that's set up (Google Chat and/or Telegram). Backfilled marks don't trigger alerts. Each pair is one line:

  ```
  *THBT prices: 6-hour capture at 15 Oct 2026, 18:00 ICT (Bank Rate of 15 Oct)*
  THBT / USDC: Uniswap: 33.21, Bank Rate: 33.01, Deviation: +0.61%
  ```

- **Send alert button** (Live rates page): posts the prices as of that moment to every alert channel, in the same format, with the sender's name in the title. If one channel fails, the others still get it and the page says which failed. Prices are fetched fresh, not from the 3-minute cache, and nothing is saved to the price history. To avoid double posts, it can be used once a minute across everyone.
- **Storage:** Supabase tables `public.thbt_price_marks` and `public.thbt_bank_rates` in "jamesliew-abc's Project". Captures from the earlier schedule (09:00, 15:00, 21:00, 03:00) stay in the table but are ignored. To remove them, run `delete from public.thbt_price_marks where extract(hour from mark_at at time zone 'UTC') not in (5, 11, 17, 23);` in the SQL Editor. Row level security is on with no policies, so only the Worker's secret key can read or write it.

### Setup

1. **Supabase key.** In Supabase, open the project → **Project Settings → API Keys → Secret keys**, create a key, and add it to the Worker as the secret **`SUPABASE_SECRET_KEY`**. A legacy `service_role` key also works. The project URL is already in `wrangler.toml`.
2. **Google Chat webhook.** In Google Chat, in a browser rather than the mobile app, open the space → click its name → **Apps & integrations → Add webhooks**. Name it (e.g. "THBT prices"), save, then use **⋮ → Copy link**. Add that URL to the Worker as the secret **`GOOGLE_CHAT_WEBHOOK_URL`**. Treat it like a password: anyone with it can post to the space.
   - If **Add webhooks** is missing, your Workspace has turned incoming webhooks off. Everything else still works, just without alerts.
3. **Telegram (optional).** See [Telegram alerts](#telegram-alerts) below.
4. **Optional:** set `DASHBOARD_URL` in `wrangler.toml` to the dashboard address. Alerts then include an "Open price history" link.
5. Deploy (merge to `main`), then open **Price history** or **Deviation history** once to start the 90-day backfill.

### Deviation alerts

Besides the 6-hourly captures, the Worker checks the live deviation of every pair **every 15 minutes** (at :00, :15, :30 and :45) and alerts the same channels when a pair's status changes:

| When | Alert |
|---|---|
| A pair goes over 2% | ⚠️ `THBT / EURC: Uniswap: 38.95, Bank Rate: 38.00, Deviation: +2.50% (now over 2%)` |
| It goes on to over 4% | ⚠️ `… (now over 4%)` |
| It comes back within 2% | ✅ `… (back within 2%)` |

- A pair that **stays** out of range doesn't alert again, so a long deviation sends one alert, not one every 15 minutes. Easing from over 4% to over 2% is recorded without an alert.
- To stop a price sitting right at a threshold from flapping, a pair only counts as back below a threshold once it's at least **0.2 percentage points** under it (e.g. below 1.8% to be "back within 2%").
- Several pairs changing in the same check are combined into one message.
- If every channel fails, nothing is recorded and the alert is retried at the next check.
- Each pair's last status is kept in the `RATES_CACHE` KV namespace, so the check needs that binding (it's already set up).
- **THBT / THBK** has its own, tighter thresholds: alerts at **0.5%** (now over 0.5%), **1%** for the second step, and "back within 0.5%" once it's below **0.45%** (0.05 pp margin). It's compared with a fixed 1:1 peg, so its lines read `THBT / THBK: Uniswap: 1.0062, Peg: 1.0000, Deviation: +0.62% (now over 0.5%)`.
- **Pause it** with `DEVIATION_ALERTS = "off"` in `wrangler.toml`. The thresholds are the same `DEVIATION_YELLOW` / `DEVIATION_RED` the dashboard uses.
- **Usage:** about 100 subgraph queries a day (one per check), well within The Graph's free allowance. It uses one of Cloudflare's cron trigger slots; the free plan allows 5 per account across all your Workers, and this Worker now uses 3.

### Telegram alerts

Alerts can go to a Telegram channel (or group) as well as, or instead of, Google Chat. You need the Telegram app and about 10 minutes; nobody else has to approve anything.

1. **Create the bot.** In Telegram, open a chat with **@BotFather** (the official one, with the blue tick), send `/newbot`, and follow the prompts: a display name (e.g. "THBT Price Alerts") and a username ending in `bot` (e.g. `thbt_price_alerts_bot`). BotFather replies with a **bot token** like `123456789:AAH…`. Keep it private: anyone with it can post as the bot.
2. **Create the channel.** Tap ✏️ / **New Channel**, name it (e.g. "THBT Price Alerts"), and choose **Private** so only people you invite can join. (A **group** also works if the team wants to chat underneath the alerts: create a group and add the bot as a member instead.)
3. **Add the bot as an administrator.** Open the channel → its name → **Administrators → Add Admin**, search for the bot's username, and keep only **Post messages** turned on. Bots can't post to channels unless they're admins.
4. **Find the channel's chat ID** (in any browser, nothing to install). Post any message in the channel (e.g. "hello"). Then open this address, with your bot token in place of `<bot token>` (keep the word `bot` in front of it):

   ```
   https://api.telegram.org/bot<bot token>/getUpdates
   ```

   In the text that appears, find `"chat":{"id":-100…` next to your channel's title, and copy that number including the minus sign. If you only see `{"ok":true,"result":[]}`, post another message in the channel and refresh. Treat that address like the token itself: don't share it.
5. **Add two Worker secrets:** **`TELEGRAM_BOT_TOKEN`** (the bot token) and **`TELEGRAM_CHAT_ID`** (the chat ID). No redeploy is needed.
6. **Test it:** press **Send alert** on the Live rates page. The note next to the button should say it was sent to Telegram, and the message should appear in the channel. If it says Telegram failed with "not enough rights", check step 3; with "chat not found", check the chat ID.

**Optional, with Node.js and a local clone of this repo:** `node scripts/telegram-setup.mjs <bot token>` from the `shared-dashboard` folder lists the chats the bot can see, and `node scripts/telegram-setup.mjs <bot token> <chat id>` sends a test message. It does the same as steps 4 and 6.

To invite colleagues, share the channel's invite link (channel → name → **Invite Links**). To stop Telegram alerts, delete the two secrets. To move them to another channel, add the bot there and change `TELEGRAM_CHAT_ID`.

Supabase pauses free projects after about a week without activity. The Worker reads and writes every 6 hours, which should keep the project active.

## Day to day

- **Adding someone (links):** run `scripts/new-link.mjs`, add the line to `VIEWER_LINKS`, send the link. Updating the secret doesn't need a redeploy.
- **Removing someone (links):** delete their line from `VIEWER_LINKS`. Their link and remembered browser stop working within seconds. If a link might have been forwarded, replace it with a new one.
- **Adding or removing someone (emailed code):** change the Access policy in Zero Trust.
- **Rotating a key:** update the secret in the Worker's settings. It takes effect within seconds.
- **Changing pools or thresholds:** edit `PAIRS` or `DEVIATION_RED` / `DEVIATION_YELLOW` in `src/worker.js` and push to `main`. Keep `dashboard.html` in step if you change the rules. A new pair also needs adding to the `symbol` check on the Supabase table.
- **Alerts stopped?** Check the Worker's **Logs** around a mark: each run logs a line starting with `scheduled capture`. Deviation checks log a `deviation check` line whenever they send (or fail to send) an alert. To move alerts to another space, replace the `GOOGLE_CHAT_WEBHOOK_URL` secret. If only one channel is failing, **Send alert** shows that channel's error.
- **Local testing:** `npx wrangler dev --var ALLOW_UNAUTHENTICATED:true` with a `.dev.vars` file holding the two keys. Never set `ALLOW_UNAUTHENTICATED` on the deployed Worker.

## Limitations

- **Links can be forwarded.** Anyone holding a working link can open the dashboard, so treat links like passwords and give one per person, so you can turn off just that one. If the dashboard should be limited to named people with no exceptions, use the emailed code instead.
- **Remembered links last a year** in that browser, unless you turn the link off first. Clearing browser data means opening the original link again.
- **Emailed-code sign-ins** last for the Access session length you choose (24 hours by default). When a session ends, the page shows "Sign in again".
- Like `dashboard.html`, the page only refreshes while someone has it open. Alerts when nobody is watching would need a scheduled job.
- GitHub Pages also publishes this folder because it deploys the whole repo, but the copy there holds no keys and shows nothing without the Worker behind it.
