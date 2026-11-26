create view public.kout_admin_packages
with (security_invoker = true)
as
select distinct on (package_key) product_id, package_key, title, coins, kwd_price, active, sort
from public.iap_products
where (select kout_admin_private.can_manage())
order by package_key, active desc, product_id;

revoke all on public.kout_admin_packages from public, anon, authenticated;
grant select on public.kout_admin_packages to authenticated;

create or replace function kout_admin_private.update_catalog(p_product text, p_title text, p_kwd_price numeric)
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

  select * into strict product from public.iap_products where product_id = p_product;
  -- Lock the whole package in a fixed order so edits through aliases are serialized.
  perform 1 from public.iap_products where package_key = product.package_key
    order by product_id for update;
  select * into strict product from public.iap_products where product_id = p_product;
  update public.iap_products
    set title = btrim(p_title), kwd_price = p_kwd_price
    where package_key = product.package_key
      and (title is distinct from btrim(p_title) or kwd_price is distinct from p_kwd_price);
  if not found then return; end if;

  insert into public.kout_admin_audit (actor_id, action, target, details)
  values (auth.uid(), 'catalog_update', p_product,
    jsonb_build_object('package', product.package_key, 'previous_title', product.title,
                       'title', btrim(p_title), 'previous_price', product.kwd_price, 'price', p_kwd_price));
end;
$$;
