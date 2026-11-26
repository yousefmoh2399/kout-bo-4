create schema if not exists kout_admin_private;
revoke all on schema kout_admin_private from public, anon, authenticated;
grant usage on schema kout_admin_private to authenticated;

create table kout_admin_private.members (
  user_id uuid primary key references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);
revoke all on kout_admin_private.members from public, anon, authenticated;

create function kout_admin_private.is_member()
returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from kout_admin_private.members as member
    where member.user_id = (select auth.uid())
  ) and coalesce((select auth.jwt() ->> 'is_anonymous'), 'false') = 'false';
$$;
revoke all on function kout_admin_private.is_member() from public, anon, authenticated;
grant execute on function kout_admin_private.is_member() to authenticated;

create function kout_admin_private.can_manage()
returns boolean
language sql stable security invoker set search_path = '' as $$
  select coalesce((select auth.jwt() ->> 'aal') = 'aal2', false)
    and (select kout_admin_private.is_member());
$$;
revoke all on function kout_admin_private.can_manage() from public, anon, authenticated;
grant execute on function kout_admin_private.can_manage() to authenticated;

create function public.kout_dashboard_membership()
returns boolean
language sql stable security invoker set search_path = '' as $$
  select kout_admin_private.is_member();
$$;
revoke all on function public.kout_dashboard_membership() from public, anon, authenticated;
grant execute on function public.kout_dashboard_membership() to authenticated;

create policy "verified game admins read rooms" on public.rooms for select to authenticated
  using ((select kout_admin_private.can_manage()));
create policy "verified game admins read payments" on public.payments for select to authenticated
  using ((select kout_admin_private.can_manage()));
create policy "verified game admins read ledger" on public.coin_transactions for select to authenticated
  using ((select kout_admin_private.can_manage()));
create policy "verified game admins read catalog" on public.iap_products for select to authenticated
  using ((select kout_admin_private.can_manage()));

create table public.kout_admin_audit (
  id bigint generated always as identity primary key,
  actor_id uuid not null,
  action text not null check (action in ('support_note', 'catalog_update')),
  target text not null,
  details jsonb not null,
  created_at timestamptz not null default now()
);
alter table public.kout_admin_audit enable row level security;
revoke all on public.kout_admin_audit from public, anon, authenticated;
grant select on public.kout_admin_audit to authenticated;
create policy "verified game admins read audit" on public.kout_admin_audit
  for select to authenticated using ((select kout_admin_private.can_manage()));

create function kout_admin_private.add_note(p_kind text, p_target text, p_text text)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  valid_target boolean;
begin
  if not (select kout_admin_private.can_manage()) then raise insufficient_privilege; end if;
  if p_kind is null or p_target is null or p_text is null
     or char_length(p_target) > 120 or char_length(btrim(p_text)) not between 3 and 500 then
    raise exception 'invalid_note';
  end if;
  case p_kind
    when 'player' then
      select exists(select 1 from public.profiles where id::text = p_target) into valid_target;
    when 'payment' then
      select exists(select 1 from public.payments where id::text = p_target) into valid_target;
    when 'room' then
      select exists(select 1 from public.rooms where code = p_target) into valid_target;
    else
      raise exception 'invalid_target';
  end case;
  if not valid_target then raise exception 'invalid_target'; end if;
  insert into public.kout_admin_audit (actor_id, action, target, details)
  values (auth.uid(), 'support_note', p_target, jsonb_build_object('kind', p_kind, 'text', btrim(p_text)));
end;
$$;

create function kout_admin_private.update_catalog(p_product text, p_title text, p_kwd_price numeric)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  product public.iap_products;
begin
  if not (select kout_admin_private.can_manage()) then raise insufficient_privilege; end if;
  if p_title is null or p_kwd_price is null or char_length(btrim(p_title)) not between 2 and 50
      or p_kwd_price not between 0.100 and 500 or scale(p_kwd_price) > 3 then
    raise exception 'invalid_offer';
  end if;
  select * into strict product from public.iap_products where product_id = p_product for update;
  if product.title = btrim(p_title) and product.kwd_price = p_kwd_price then return; end if;
  update public.iap_products set title = btrim(p_title), kwd_price = p_kwd_price where product_id = p_product;
  insert into public.kout_admin_audit (actor_id, action, target, details)
  values (auth.uid(), 'catalog_update', p_product,
    jsonb_build_object('previous_title', product.title, 'title', btrim(p_title),
                       'previous_price', product.kwd_price, 'price', p_kwd_price));
end;
$$;

create function public.kout_add_admin_note(p_kind text, p_target text, p_text text)
returns void language sql security invoker set search_path = '' as $$
  select kout_admin_private.add_note(p_kind, p_target, p_text);
$$;

create function public.kout_update_catalog(p_product text, p_title text, p_kwd_price numeric)
returns void language sql security invoker set search_path = '' as $$
  select kout_admin_private.update_catalog(p_product, p_title, p_kwd_price);
$$;

revoke all on function kout_admin_private.add_note(text, text, text),
  kout_admin_private.update_catalog(text, text, numeric),
  public.kout_add_admin_note(text, text, text), public.kout_update_catalog(text, text, numeric)
  from public, anon, authenticated;

grant execute on function kout_admin_private.add_note(text, text, text),
  kout_admin_private.update_catalog(text, text, numeric),
  public.kout_add_admin_note(text, text, text), public.kout_update_catalog(text, text, numeric)
  to authenticated;
