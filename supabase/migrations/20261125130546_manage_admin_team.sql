alter table kout_admin_private.members
  add column role text not null default 'admin' check (role in ('owner', 'admin'));

create table kout_admin_private.team_enrollments (
  email text primary key check (email = lower(btrim(email))),
  code_hash text not null check (code_hash ~ '^[0-9a-f]{64}$'),
  role text not null check (role in ('owner', 'admin')),
  expires_at timestamptz not null
);
revoke all on table kout_admin_private.team_enrollments from public, anon, authenticated;

alter table public.kout_admin_audit drop constraint kout_admin_audit_action_check;
alter table public.kout_admin_audit add constraint kout_admin_audit_action_check
  check (action in ('support_note', 'catalog_update', 'owner_enrolled', 'admin_granted', 'admin_revoked'));

create function kout_admin_private.claim_enrollment(p_code text) returns boolean
language plpgsql security definer set search_path = '' as $$
declare
  member_id uuid := auth.uid();
  confirmed_email text;
  enrollment_role text;
begin
  select lower(u.email) into confirmed_email from auth.users u
    where u.id = member_id and u.email_confirmed_at is not null and not u.is_anonymous;
  if p_code is null or p_code !~ '^[0-9a-f]{48}$' then return false; end if;
  delete from kout_admin_private.team_enrollments
    where email = confirmed_email and expires_at > now()
      and code_hash = encode(sha256(convert_to(p_code, 'UTF8')), 'hex')
    returning role into enrollment_role;
  if not found then return false; end if;

  insert into kout_admin_private.members (user_id, role) values (member_id, enrollment_role)
    on conflict (user_id) do update set role = 'owner' where excluded.role = 'owner';
  if not found then return false; end if;
  insert into public.kout_admin_audit (actor_id, action, target, details)
    values (member_id, case when enrollment_role = 'owner' then 'owner_enrolled' else 'admin_granted' end,
      member_id::text, '{}'::jsonb);
  return true;
end;
$$;

create function kout_admin_private.is_owner() returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(auth.jwt() ->> 'aal' = 'aal2', false)
    and exists (select 1 from kout_admin_private.members where user_id = auth.uid() and role = 'owner');
$$;

create function kout_admin_private.list_team()
returns table (user_id uuid, email text, role text)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not (select kout_admin_private.is_owner()) then raise insufficient_privilege; end if;
  return query select m.user_id, u.email::text, m.role
    from kout_admin_private.members m join auth.users u on u.id = m.user_id
    order by (m.role = 'owner') desc, lower(u.email);
end;
$$;

create function kout_admin_private.invite_admin(p_email text, p_hash text) returns boolean
language plpgsql security definer set search_path = '' as $$
declare
  target_email text := lower(btrim(p_email));
begin
  if not (select kout_admin_private.is_owner()) then raise insufficient_privilege; end if;
  if target_email is null or char_length(target_email) > 254 or target_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'
      or p_hash is null or p_hash !~ '^[0-9a-f]{64}$' then return false; end if;
  if exists (select 1 from kout_admin_private.members m join auth.users u on u.id = m.user_id
    where lower(u.email) = target_email) then return false; end if;
  insert into kout_admin_private.team_enrollments (email, code_hash, role, expires_at)
    values (target_email, p_hash, 'admin', now() + interval '2 days')
    on conflict (email) do update set code_hash = excluded.code_hash, expires_at = excluded.expires_at
    where team_enrollments.role = 'admin';
  return found;
end;
$$;

create function kout_admin_private.revoke_admin(p_user uuid) returns boolean
language plpgsql security definer set search_path = '' as $$
begin
  if not (select kout_admin_private.is_owner()) then raise insufficient_privilege; end if;
  delete from kout_admin_private.members where user_id = p_user and role = 'admin';
  if not found then return false; end if;

  insert into public.kout_admin_audit (actor_id, action, target, details)
    values (auth.uid(), 'admin_revoked', p_user::text, '{}'::jsonb);
  return true;
end;
$$;

create function public.kout_dashboard_claim_enrollment(p_code text) returns boolean
language sql security invoker set search_path = '' as $$
  select kout_admin_private.claim_enrollment(p_code);
$$;
create function public.kout_dashboard_is_owner() returns boolean
language sql stable security invoker set search_path = '' as $$
  select kout_admin_private.is_owner();
$$;
create function public.kout_dashboard_team() returns table (user_id uuid, email text, role text)
language sql stable security invoker set search_path = '' as $$
  select * from kout_admin_private.list_team();
$$;
create function public.kout_dashboard_invite_admin(p_email text, p_hash text) returns boolean
language sql security invoker set search_path = '' as $$
  select kout_admin_private.invite_admin(p_email, p_hash);
$$;
create function public.kout_dashboard_revoke_admin(p_user uuid) returns boolean
language sql security invoker set search_path = '' as $$
  select kout_admin_private.revoke_admin(p_user);
$$;

revoke all on function kout_admin_private.claim_enrollment(text), kout_admin_private.is_owner(),
  kout_admin_private.list_team(), kout_admin_private.invite_admin(text, text), kout_admin_private.revoke_admin(uuid),
  public.kout_dashboard_claim_enrollment(text), public.kout_dashboard_is_owner(), public.kout_dashboard_team(),
  public.kout_dashboard_invite_admin(text, text), public.kout_dashboard_revoke_admin(uuid) from public, anon, authenticated;

grant execute on function kout_admin_private.claim_enrollment(text), kout_admin_private.is_owner(),
  kout_admin_private.list_team(), kout_admin_private.invite_admin(text, text), kout_admin_private.revoke_admin(uuid),
  public.kout_dashboard_claim_enrollment(text), public.kout_dashboard_is_owner(), public.kout_dashboard_team(),
  public.kout_dashboard_invite_admin(text, text), public.kout_dashboard_revoke_admin(uuid) to authenticated;
