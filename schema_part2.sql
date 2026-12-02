-- Run AFTER schema.sql. Adds referrals, SMS consent, reviews and safer reward claiming.

alter table customers
  add column if not exists sms_consent boolean not null default false,
  add column if not exists unsubscribed boolean not null default false,
  add column if not exists referral_code text unique,
  add column if not exists referred_by uuid references customers(id) on delete set null,
  add column if not exists birthday_sms_year int;
update customers set referral_code = upper(substr(encode(gen_random_bytes(4),'hex'),1,6)) where referral_code is null;

alter table rewards
  add column if not exists reminder_sent boolean not null default false,
  add column if not exists notified boolean not null default true;

create table if not exists feedback(
  id uuid primary key default gen_random_uuid(),
  order_id uuid unique not null references orders on delete cascade,
  rating int not null check (rating between 1 and 5),
  comment text default '',
  created_at timestamptz not null default now());
alter table feedback enable row level security;
create policy "staff all" on feedback for all to authenticated using (true) with check (true);

-- Replaces the version in schema.sql.
-- A phone number gets ONE welcome reward, ever. Codes are returned only when created,
-- so nobody can read another person's code by typing their number.
drop function if exists claim_reward(text,text,date);
create or replace function claim_reward(p_name text, p_phone text, p_birthday date, p_consent boolean, p_ref text)
returns jsonb language plpgsql security definer set search_path = public as $$
#variable_conflict use_column
declare cid uuid; is_new boolean; refid uuid; refc text;
begin
  p_phone := regexp_replace(coalesce(p_phone,''), '[^0-9+]', '', 'g');
  if length(trim(coalesce(p_name,''))) < 1 or length(p_phone) < 7 then
    raise exception 'Enter your name and a valid phone number';
  end if;
  insert into customers(name, phone, birthday, sms_consent, referral_code)
  values (left(trim(p_name),60), p_phone, p_birthday, coalesce(p_consent,false),
          upper(substr(encode(gen_random_bytes(4),'hex'),1,6)))
  on conflict (phone) do update set
    name = excluded.name,
    birthday = coalesce(excluded.birthday, customers.birthday),
    sms_consent = customers.sms_consent or excluded.sms_consent
  returning id, referral_code, (xmax = 0) into cid, refc, is_new;

  if not is_new then return jsonb_build_object('existing', true); end if;

  insert into rewards(customer_id, code, kind, expires_at)
  values (cid, 'CF-' || upper(substr(encode(gen_random_bytes(4),'hex'),1,5)), 'Free appetizer', now() + interval '14 days');

  if coalesce(trim(p_ref),'') <> '' then
    select id into refid from customers where referral_code = upper(trim(p_ref)) and id <> cid;
    if found then
      update customers set referred_by = refid where id = cid;
      insert into rewards(customer_id, code, kind, expires_at)
        values (cid, 'CF-' || upper(substr(encode(gen_random_bytes(4),'hex'),1,5)), 'Friend discount: 10% off', now() + interval '30 days');
      insert into rewards(customer_id, code, kind, expires_at, notified)
        values (refid, 'CF-' || upper(substr(encode(gen_random_bytes(4),'hex'),1,5)), 'Friend discount: 10% off', now() + interval '30 days', false);
    end if;
  end if;

  return jsonb_build_object('existing', false, 'ref_code', refc, 'rewards',
    (select jsonb_agg(jsonb_build_object('code', code, 'kind', kind, 'expires_at', expires_at) order by created_at)
       from rewards where customer_id = cid));
end $$;

-- Lets the customer's phone check whether the codes it already holds are still usable.
create or replace function reward_status(p_codes text[])
returns table(code text, kind text, expires_at timestamptz, redeemed boolean)
language sql security definer set search_path = public as $$
  select r.code, r.kind, r.expires_at, r.redeemed_at is not null
  from rewards r where r.code = any(p_codes) $$;

create or replace function submit_feedback(p_order uuid, p_rating int, p_comment text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from orders where id = p_order) then raise exception 'Order not found'; end if;
  insert into feedback(order_id, rating, comment) values (p_order, p_rating, left(coalesce(p_comment,''),500))
  on conflict (order_id) do update set rating = excluded.rating,
    comment = case when excluded.comment <> '' then excluded.comment else feedback.comment end;
end $$;

grant execute on function claim_reward(text,text,date,boolean,text), reward_status(text[]), submit_feedback(uuid,int,text) to anon, authenticated;
