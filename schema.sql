-- Run this whole file once in Supabase: SQL Editor > New query > Run
create extension if not exists pgcrypto;

create table menu_items(
  id uuid primary key default gen_random_uuid(),
  name text not null, description text default '',
  price numeric(8,2) not null check (price >= 0),
  category text not null default 'Other',
  tags text[] not null default '{}',
  available boolean not null default true,
  sort int not null default 0);

create table customers(
  id uuid primary key default gen_random_uuid(),
  name text not null, phone text unique not null, birthday date,
  created_at timestamptz not null default now());

create table rewards(
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references customers on delete cascade,
  code text unique not null,
  kind text not null default 'Free appetizer',
  expires_at timestamptz not null,
  redeemed_at timestamptz,
  created_at timestamptz not null default now());

create table orders(
  id uuid primary key default gen_random_uuid(),
  customer_name text not null, table_no text default '', note text default '',
  total numeric(8,2) not null,
  status text not null default 'new' check (status in ('new','preparing','ready','done')),
  created_at timestamptz not null default now());

create table order_items(
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references orders on delete cascade,
  name text not null, price numeric(8,2) not null, qty int not null check (qty > 0));

-- Security: the public (anon) can only read the available menu.
-- Everything else goes through the functions below. Signed-in staff can do anything.
alter table menu_items enable row level security;
alter table customers enable row level security;
alter table rewards enable row level security;
alter table orders enable row level security;
alter table order_items enable row level security;

create policy "public reads menu" on menu_items for select to anon using (available);
create policy "staff all" on menu_items for all to authenticated using (true) with check (true);
create policy "staff all" on customers for all to authenticated using (true) with check (true);
create policy "staff all" on rewards for all to authenticated using (true) with check (true);
create policy "staff all" on orders for all to authenticated using (true) with check (true);
create policy "staff all" on order_items for all to authenticated using (true) with check (true);

-- Customer claims the reward. One active reward per phone number.
create or replace function claim_reward(p_name text, p_phone text, p_birthday date)
returns table(code text, kind text, expires_at timestamptz)
language plpgsql security definer set search_path = public as $$
declare cid uuid; r rewards;
begin
  p_phone := regexp_replace(coalesce(p_phone,''), '[^0-9+]', '', 'g');
  if length(trim(coalesce(p_name,''))) < 1 or length(p_phone) < 7 then
    raise exception 'Enter your name and a valid phone number';
  end if;
  insert into customers(name, phone, birthday) values (trim(p_name), p_phone, p_birthday)
  on conflict (phone) do update set name = excluded.name, birthday = coalesce(excluded.birthday, customers.birthday)
  returning id into cid;
  select * into r from rewards where customer_id = cid and redeemed_at is null and rewards.expires_at > now()
    order by created_at desc limit 1;
  if not found then
    insert into rewards(customer_id, code, expires_at)
    values (cid, 'CF-' || upper(substr(encode(gen_random_bytes(4),'hex'),1,5)), now() + interval '14 days')
    returning * into r;
  end if;
  return query select r.code, r.kind, r.expires_at;
end $$;

-- Prices are read from the menu here, so customers cannot change them.
create or replace function place_order(p_name text, p_table text, p_note text, p_items jsonb)
returns uuid language plpgsql security definer set search_path = public as $$
declare oid uuid; tot numeric := 0; it jsonb; m menu_items; q int;
begin
  if jsonb_array_length(coalesce(p_items,'[]'::jsonb)) = 0 then raise exception 'Your order is empty'; end if;
  insert into orders(customer_name, table_no, note, total)
  values (left(trim(coalesce(p_name,'Guest')),60), left(coalesce(p_table,''),20), left(coalesce(p_note,''),300), 0)
  returning id into oid;
  for it in select * from jsonb_array_elements(p_items) loop
    q := least(greatest((it->>'qty')::int,1),50);
    select * into m from menu_items where id = (it->>'id')::uuid and available;
    if not found then raise exception 'An item is no longer available'; end if;
    insert into order_items(order_id, name, price, qty) values (oid, m.name, m.price, q);
    tot := tot + m.price * q;
  end loop;
  update orders set total = tot where id = oid;
  return oid;
end $$;

create or replace function get_order_status(p_id uuid)
returns text language sql security definer set search_path = public as
$$ select status from orders where id = p_id $$;

grant execute on function claim_reward(text,text,date), place_order(text,text,text,jsonb), get_order_status(uuid) to anon, authenticated;

-- Live updates for the staff screen
alter publication supabase_realtime add table orders;

-- Starter menu (edit or delete in the staff app)
insert into menu_items(name,description,price,category,tags,sort) values
('Flat White','Double shot, steamed milk',4.00,'Coffee','{}',1),
('Espresso','Double shot',3.00,'Coffee','{vegan}',2),
('Banana Bread','Toasted, with butter',5.00,'Food','{vegetarian}',3),
('Avocado Toast','Sourdough, chilli, lime',9.50,'Food','{vegan}',4);
