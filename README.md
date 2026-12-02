# Cafe system (complete)

QR code on the table → free-appetizer offer → menu with an AI assistant → order → live progress → star review.
Staff app: live orders, redeem codes, menu editor, customers, feedback.
Automatic texts: birthday gift, reward reminders, referral rewards.
Plain HTML/CSS/JS, Supabase for data, three small Supabase Edge Functions. No build step.

## Files
| File | Purpose |
|---|---|
| `index.html` | Customer page |
| `admin.html` | Staff page (sign-in required) |
| `config.js` | Your keys, cafe name, offer wording, Google review link |
| `styles.css` | Shared look |
| `schema.sql`, `schema_part2.sql` | Database. Run both, in that order |
| `cron.sql` | Schedules the daily texts |
| `supabase/functions/menu-chat` | AI menu assistant (Claude) |
| `supabase/functions/daily-sms` | Birthday, reminder and referral texts (Twilio) |
| `supabase/functions/sms-webhook` | Records STOP/START replies |

## Accounts you need
Supabase (free tier works), Anthropic API key (console.anthropic.com), Twilio account with a phone number (twilio.com). A static host: Netlify, Cloudflare Pages or GitHub Pages.
In many countries Twilio requires number/sender registration before you can text customers. Start that early.

## Step 1: Database
1. Create a Supabase project.
2. SQL Editor: run `schema.sql`, then `schema_part2.sql`.
3. Authentication > Sign In / Providers: turn **off** "Allow new users to sign up".
4. Authentication > Users > Add user: one login per staff member. Any signed-in user is staff.

## Step 2: Config
Project Settings > API: copy the Project URL and `anon` key into `config.js`. Set `CAFE_NAME`, `CURRENCY`, and `GOOGLE_REVIEW_URL`. Never put the `service_role` key in these files.

## Step 3: Edge functions
Install the Supabase CLI, then in this folder:
```
supabase login
supabase link --project-ref YOUR-PROJECT-REF
supabase secrets set ANTHROPIC_API_KEY=sk-ant-... CAFE_NAME="Your Cafe" \
  TWILIO_ACCOUNT_SID=AC... TWILIO_AUTH_TOKEN=... TWILIO_FROM=+15551234567 \
  CRON_SECRET=make-up-a-long-random-string DEFAULT_COUNTRY_CODE=+1 \
  SMS_WEBHOOK_URL=https://YOUR-PROJECT-REF.supabase.co/functions/v1/sms-webhook
supabase functions deploy menu-chat
supabase functions deploy daily-sms --no-verify-jwt
supabase functions deploy sms-webhook --no-verify-jwt
```
Optional: `CLAUDE_MODEL` (default `claude-haiku-5-5`).
`DEFAULT_COUNTRY_CODE` is added to numbers that customers type without a `+`.

## Step 4: Twilio webhook and daily schedule
- Twilio Console > Phone Numbers > your number > Messaging: "A message comes in" → Webhook, `POST`, URL = the `SMS_WEBHOOK_URL` above.
- Supabase Database > Extensions: enable `pg_cron` and `pg_net`.
- Open `cron.sql`, replace `YOUR-PROJECT-REF` and `YOUR-CRON-SECRET`, run it. Texts go out daily at 09:00 UTC (edit the hour).

## Step 5: Publish
Upload the folder (`index.html`, `admin.html`, `config.js`, `styles.css`) to your static host. HTTPS is required.
Make one QR code per table pointing to `https://YOUR-SITE/?table=7`.

## Test it (10 minutes)
1. Open the site on a phone. Claim the reward with your real number and tick the text box.
2. Ask the assistant "anything vegan?" and add its suggestion.
3. Place an order. On `admin.html` it appears with a beep. Move it to ready, then done. The phone updates and asks for a rating.
4. Redeem tab: enter the code, then redeem it. Entering it again must say "Already redeemed".
5. Test texts: in Supabase, set your customer's `birthday` to the date 7 days from today, then Edge Functions > daily-sms > invoke with header `x-cron-secret`. You should get a text and a new "Birthday gift" code.
6. Referral: send your share link to a friend (or open it in a private window with another number). Both get "Friend discount: 10% off". The inviter's code is texted next morning, or find it in Redeem by phone number.

## Rules built in
- One welcome reward per phone number. Reward codes are shown once, so nobody can look up another person's code from their number.
- Order prices are set on the server from the menu.
- Texts only go to customers who ticked the box and have not replied STOP.
- The AI assistant answers only from your menu and always tells guests to confirm allergies with staff.

## Known limits
- Referral abuse: someone can sign up a second number of their own. Staff redeem codes by hand, so spot-check.
- Payment is at the counter.
- The AI chat limit is a simple per-minute cap. Set a monthly spend limit in the Anthropic console.
- Check your local rules for marketing texts and stored personal data (consent wording is in `index.html`).
