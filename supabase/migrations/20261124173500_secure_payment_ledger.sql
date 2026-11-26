-- Run after the game schema and the points schema when restoring a blank database.
create table if not exists public.iap_products (
  product_id text primary key,
  package_key text not null,
  coins integer not null check (coins > 0),
  kwd_price numeric(12,3) not null check (kwd_price > 0),
  usd_price numeric(12,2),
  title text not null,
  sort integer not null default 0,
  active boolean not null default true
);

insert into public.iap_products
  (product_id, package_key, coins, kwd_price, usd_price, title, sort)
select prefix || '.coins_' || pack, pack, coins, kwd, usd, title, rank
from (values ('com.faisal.koutbo4'), ('com.faisal.koutbo_4')) as prefixes(prefix)
cross join (values
  ('500', 500, 0.500, 1.99, 'صرة البداية', 1),
  ('1000', 1000, 1.000, 2.99, 'كيس النقاط', 2),
  ('5000', 5500, 5.000, 14.99, 'صرة الديوانية', 3),
  ('15000', 17500, 15.000, 49.99, 'صندوق المحترفين', 4),
  ('50000', 65000, 50.000, 149.99, 'خزانة النقاط الكبرى', 5)
) as products(pack, coins, kwd, usd, title, rank)
on conflict (product_id) do nothing;

create table if not exists public.payments (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  provider text not null check (provider in ('apple', 'myfatoorah')),
  product_id text not null,
  coins integer not null check (coins > 0),
  amount numeric,
  currency text,
  status text not null default 'pending'
    check (status in ('pending', 'paid', 'failed', 'canceled', 'expired', 'refunded')),
  provider_ref text,
  provider_payment_id text,
  payment_method text,
  environment text,
  error text,
  raw jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  paid_at timestamptz,
  refunded_at timestamptz,
  unique(provider, provider_ref)
);

create index if not exists payments_user_idx on public.payments(user_id, created_at desc);
create index if not exists payments_pending_idx on public.payments(status, created_at) where status = 'pending';

alter table public.payments enable row level security;
alter table public.iap_products enable row level security;
drop policy if exists "payments select own" on public.payments;
create policy "payments select own" on public.payments
  for select to authenticated using (user_id = (select auth.uid()));
drop policy if exists "products readable" on public.iap_products;
create policy "products readable" on public.iap_products
  for select to anon, authenticated using (active);

revoke all on public.payments, public.iap_products from public, anon, authenticated;
grant select (id, user_id, provider, product_id, coins, amount, currency, status,
  provider_ref, payment_method, environment, created_at, paid_at, refunded_at)
  on public.payments to authenticated;
grant select on public.iap_products to anon, authenticated;
grant all on public.payments, public.iap_products to service_role;

alter table public.coin_transactions drop constraint if exists coin_transactions_type_check;
alter table public.coin_transactions add constraint coin_transactions_type_check
  check (type in ('welcome_bonus', 'apple_purchase', 'myfatoorah_purchase', 'room_entry',
    'room_win', 'room_refund', 'room_extend_time', 'admin_gift', 'purchase_refund'));
create unique index if not exists coin_transactions_order_id_uniq
  on public.coin_transactions(order_id) where order_id is not null;

revoke insert, update, delete, truncate on public.profiles, public.coin_transactions
  from public, anon, authenticated;

create table if not exists public.apple_payment_events (
  transaction_id text not null,
  environment text not null,
  signed_at bigint not null,
  revoked boolean not null,
  primary key (transaction_id, environment)
);
create table if not exists public.myfatoorah_payment_refunds (
  refund_id text not null,
  environment text not null,
  payment_id uuid not null references public.payments(id) on delete cascade,
  amount numeric(12,3) not null check (amount > 0),
  primary key (refund_id, environment)
);
create index if not exists myfatoorah_payment_refunds_payment_idx
  on public.myfatoorah_payment_refunds(payment_id);
alter table public.apple_payment_events enable row level security;
alter table public.myfatoorah_payment_refunds enable row level security;
revoke all on public.apple_payment_events, public.myfatoorah_payment_refunds
  from public, anon, authenticated;
grant all on public.apple_payment_events, public.myfatoorah_payment_refunds to service_role;

create or replace function public.credit_payment(
  p_payment_id uuid,
  p_method text default null,
  p_raw jsonb default null
) returns bigint
language plpgsql security definer set search_path = '' as $$
declare
  payment public.payments;
  balance bigint;
  ledger_type text;
  prior_credit public.coin_transactions;
begin
  select * into strict payment from public.payments where id = p_payment_id;
  if payment.provider_ref is null then raise exception 'payment_reference_required'; end if;
  perform pg_advisory_xact_lock(hashtextextended(payment.provider || ':' || payment.provider_ref, 0));
  select * into strict payment from public.payments where id = p_payment_id for update;
  if payment.status = 'refunded' or (payment.provider = 'apple' and exists (
    select 1 from public.apple_payment_events
    where transaction_id = payment.provider_ref and environment = payment.environment and revoked
  )) then raise exception 'payment_refunded'; end if;

  if payment.status = 'paid' then
    return (select coins from public.profiles where id = payment.user_id);
  end if;

  ledger_type := case when payment.provider = 'apple' then 'apple_purchase' else 'myfatoorah_purchase' end;
  select * into prior_credit from public.coin_transactions
  where order_id = payment.provider_ref and type = ledger_type;
  if found and (prior_credit.user_id <> payment.user_id or prior_credit.amount <> payment.coins) then
    raise exception 'historical_payment_conflict';
  end if;

  insert into public.profiles (id, name, is_guest, coins)
  values (payment.user_id, 'لاعب', false, 0) on conflict (id) do nothing;

  if prior_credit.id is null then
    update public.profiles set coins = coins + payment.coins, updated_at = now()
      where id = payment.user_id returning coins into balance;
    insert into public.coin_transactions (user_id, amount, type, order_id, balance_after, description)
    values (payment.user_id, payment.coins, ledger_type, payment.provider || ':' ||
      payment.provider_ref, balance, payment.product_id);
  else
    select coins into strict balance from public.profiles where id = payment.user_id;
  end if;

  update public.payments set status = 'paid', paid_at = now(), updated_at = now(), error = null,
    payment_method = coalesce(p_method, payment_method), raw = coalesce(p_raw, raw)
    where id = payment.id;
  return balance;
end $$;

create or replace function public.apply_apple_payment_event(
  p_transaction_id text, p_environment text, p_signed_at bigint, p_revoked boolean
) returns void
language plpgsql security definer set search_path = '' as $$
declare
  payment public.payments;
  delta integer;
  balance bigint;
begin
  perform pg_advisory_xact_lock(hashtextextended('apple:' || p_transaction_id, 0));
  insert into public.apple_payment_events as event (transaction_id, environment, signed_at, revoked)
    values (p_transaction_id, p_environment, p_signed_at, p_revoked)
    on conflict (transaction_id, environment) do update
      set signed_at = excluded.signed_at, revoked = excluded.revoked
      where event.signed_at < excluded.signed_at;
  if not found then return; end if;

  select * into payment from public.payments
    where provider = 'apple' and provider_ref = p_transaction_id and environment = p_environment
    for update;
  if not found then return; end if;

  if p_revoked and payment.status <> 'refunded' then
    delta := case when payment.status = 'paid' then -payment.coins else 0 end;
    update public.payments set status = 'refunded', refunded_at = now(), updated_at = now()
      where id = payment.id;
  elsif not p_revoked and payment.status = 'refunded' then
    delta := case when payment.paid_at is not null then payment.coins else 0 end;
    update public.payments set status = case when delta > 0 then 'paid' else 'pending' end,
      refunded_at = null, updated_at = now() where id = payment.id;
  else
    return;
  end if;

  if delta <> 0 then
    update public.profiles set coins = coins + delta, updated_at = now()
      where id = payment.user_id returning coins into balance;
    insert into public.coin_transactions(user_id, amount, type, order_id, balance_after, description)
    values (payment.user_id, delta,
      case when delta < 0 then 'purchase_refund' else 'apple_purchase' end,
      'apple-event:' || payment.id::text || ':' || p_signed_at::text,
      balance, case when delta < 0 then 'استرداد شراء Apple' else 'عكس استرداد شراء Apple' end);
  end if;
end $$;

create or replace function public.apply_myfatoorah_refund(
  p_payment_id uuid, p_refund_id text, p_amount numeric
) returns void
language plpgsql security definer set search_path = '' as $$
declare
  payment public.payments;
  previous_total numeric;
  new_total numeric;
  delta integer;
  balance bigint;
begin
  select * into strict payment from public.payments
    where id = p_payment_id and provider = 'myfatoorah' for update;
  if payment.status = 'refunded' then return; end if;
  if payment.status <> 'paid' or payment.amount <= 0 or p_amount <= 0 or
    payment.environment is null then raise exception 'refund_requires_paid_payment'; end if;
  select coalesce(sum(amount), 0) into previous_total from public.myfatoorah_payment_refunds
    where payment_id = payment.id;
  insert into public.myfatoorah_payment_refunds(refund_id, environment, payment_id, amount)
    values (p_refund_id, payment.environment, payment.id, p_amount)
    on conflict (refund_id, environment) do nothing;
  if not found then return; end if;
  new_total := least(payment.amount, previous_total + p_amount);

  delta := floor(new_total * payment.coins / payment.amount)
    - floor(previous_total * payment.coins / payment.amount);
  if delta > 0 then
    update public.profiles set coins = coins - delta, updated_at = now()
      where id = payment.user_id returning coins into balance;
    insert into public.coin_transactions(user_id, amount, type, order_id, balance_after, description)
    values (payment.user_id, -delta, 'purchase_refund',
      'mf-refund:' || payment.environment || ':' || p_refund_id, balance, 'استرداد شراء ماي فاتورة');
  end if;
  if new_total = payment.amount then
    update public.payments set status = 'refunded', refunded_at = now(), updated_at = now()
      where id = payment.id;
  end if;
end $$;

revoke execute on function public.credit_payment(uuid, text, jsonb),
  public.apply_apple_payment_event(text, text, bigint, boolean),
  public.apply_myfatoorah_refund(uuid, text, numeric),
  public.credit_apple_purchase(uuid, int, text, text),
  public.credit_myfatoorah_purchase(uuid, int, text, numeric, text),
  public.refund_room_stakes_for_user(uuid)
  from public, anon, authenticated;
grant execute on function public.credit_payment(uuid, text, jsonb),
  public.apply_apple_payment_event(text, text, bigint, boolean),
  public.apply_myfatoorah_refund(uuid, text, numeric) to service_role;
