-- Run ONCE after you deploy the daily-sms function.
-- Replace YOUR-PROJECT-REF and YOUR-CRON-SECRET (same value you set with `supabase secrets set CRON_SECRET=...`).
-- First enable the extensions: Database > Extensions > pg_cron and pg_net.
select cron.schedule(
  'cafe-daily-sms',
  '0 9 * * *',   -- every day at 09:00 UTC; change the hour for your time zone
  $$ select net.http_post(
       url := 'https://YOUR-PROJECT-REF.supabase.co/functions/v1/daily-sms',
       headers := '{"Content-Type":"application/json","x-cron-secret":"YOUR-CRON-SECRET"}'::jsonb,
       body := '{}'::jsonb) $$);
