-- Admin controls for active VIP members and ordinary marketplace accounts.
-- The two trusted administrators are never returned as regular users and cannot be blocked.

create table if not exists public.marketplace_user_restrictions (
  user_id uuid primary key references auth.users(id) on delete cascade,
  reason text not null check (char_length(trim(reason)) between 3 and 500),
  blocked_by uuid not null references auth.users(id),
  blocked_at timestamptz not null default now()
);
alter table public.marketplace_user_restrictions enable row level security;
revoke all on public.marketplace_user_restrictions from anon, authenticated;

create or replace function public.marketplace_user_is_active(p_user_id uuid default auth.uid())
returns boolean
language sql
stable
security definer
set search_path = public, auth, pg_temp
as $$
  select p_user_id is not null and (
    exists (select 1 from public.marketplace_admins a where a.user_id = p_user_id)
    or not exists (
      select 1 from public.marketplace_user_restrictions r where r.user_id = p_user_id
    )
  );
$$;

create or replace function public.get_marketplace_account_status()
returns jsonb
language sql
stable
security definer
set search_path = public, auth, pg_temp
as $$
  select jsonb_build_object(
    'is_blocked', not public.marketplace_user_is_active(auth.uid()),
    'reason', coalesce((
      select r.reason from public.marketplace_user_restrictions r
      where r.user_id = auth.uid()
    ), '')
  );
$$;

create or replace function public.admin_list_active_vip_members()
returns table (
  user_id uuid,
  full_name text,
  email text,
  phone text,
  vip_until timestamptz
)
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
begin
  if auth.uid() is null or not public.admin_is_marketplace_admin() then
    raise exception 'ADMIN_REQUIRED';
  end if;
  return query
    select p.user_id,
      coalesce(
        nullif(trim(u.raw_user_meta_data ->> 'full_name'), ''),
        nullif(trim(u.raw_user_meta_data ->> 'name'), ''),
        nullif(trim(u.raw_user_meta_data ->> 'display_name'), ''),
        u.email,
        'User'
      ),
      coalesce(u.email, ''),
      coalesce(nullif(trim(u.raw_user_meta_data ->> 'phone'), ''), u.phone, ''),
      p.vip_until
    from public.profiles p
    join auth.users u on u.id = p.user_id
    where p.is_vip = true
      and (p.vip_until is null or p.vip_until > now())
    order by p.vip_until nulls first, u.created_at;
end;
$$;

create or replace function public.admin_revoke_vip_subscription(p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if auth.uid() is null or not public.admin_is_marketplace_admin() then
    raise exception 'ADMIN_REQUIRED';
  end if;
  if exists (select 1 from public.marketplace_admins a where a.user_id = p_user_id) then
    raise exception 'CANNOT_CHANGE_ADMIN_VIP';
  end if;
  update public.profiles
  set is_vip = false, vip_until = now()
  where user_id = p_user_id;
  if not found then raise exception 'PROFILE_NOT_FOUND'; end if;

  -- Existing VIP listings stop being unlimited when VIP is revoked.
  -- Give currently active listings a final 20-day period after revocation.
  update public.listings
  set expires_at = coalesce(expires_at, now() + interval '20 days')
  where user_id = p_user_id
    and (expires_at is null or expires_at > now());
end;
$;

create or replace function public.admin_list_regular_users()
returns table (
  user_id uuid,
  full_name text,
  email text,
  phone text,
  created_at timestamptz,
  is_blocked boolean,
  restriction_reason text
)
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
begin
  if auth.uid() is null or not public.admin_is_marketplace_admin() then
    raise exception 'ADMIN_REQUIRED';
  end if;
  return query
    select u.id,
      coalesce(
        nullif(trim(u.raw_user_meta_data ->> 'full_name'), ''),
        nullif(trim(u.raw_user_meta_data ->> 'name'), ''),
        nullif(trim(u.raw_user_meta_data ->> 'display_name'), ''),
        u.email,
        'User'
      ),
      coalesce(u.email, ''),
      coalesce(nullif(trim(u.raw_user_meta_data ->> 'phone'), ''), u.phone, ''),
      u.created_at,
      (r.user_id is not null),
      coalesce(r.reason, '')
    from auth.users u
    left join public.profiles p on p.user_id = u.id
    left join public.marketplace_user_restrictions r on r.user_id = u.id
    where not exists (
      select 1 from public.marketplace_admins a where a.user_id = u.id
    )
      and not (
        coalesce(p.is_vip, false) = true
        and (p.vip_until is null or p.vip_until > now())
      )
    order by u.created_at desc;
end;
$$;

create or replace function public.admin_set_user_access(
  p_user_id uuid,
  p_blocked boolean,
  p_reason text default ''
)
returns void
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_reason text := trim(coalesce(p_reason, ''));
begin
  if auth.uid() is null or not public.admin_is_marketplace_admin() then
    raise exception 'ADMIN_REQUIRED';
  end if;
  if p_user_id is null or p_user_id = auth.uid()
     or exists (select 1 from public.marketplace_admins a where a.user_id = p_user_id) then
    raise exception 'CANNOT_RESTRICT_ADMIN';
  end if;
  if not exists (select 1 from auth.users u where u.id = p_user_id) then
    raise exception 'USER_NOT_FOUND';
  end if;

  if p_blocked then
    if char_length(v_reason) < 3 or char_length(v_reason) > 500 then
      raise exception 'RESTRICTION_REASON_REQUIRED';
    end if;
    insert into public.marketplace_user_restrictions(user_id, reason, blocked_by, blocked_at)
    values (p_user_id, v_reason, auth.uid(), now())
    on conflict (user_id) do update
      set reason = excluded.reason,
          blocked_by = excluded.blocked_by,
          blocked_at = excluded.blocked_at;
    update auth.users
      set banned_until = now() + interval '100 years'
      where id = p_user_id;
  else
    delete from public.marketplace_user_restrictions where user_id = p_user_id;
    update auth.users set banned_until = null where id = p_user_id;
  end if;
end;
$$;

-- Restrictive policies are combined with existing ownership/participant policies.
-- A blocked account cannot continue using the marketplace with an existing JWT.
do $$
declare
  table_name text;
begin
  foreach table_name in array array[
    'listings',
    'profiles',
    'vip_payment_requests',
    'marketplace_conversations',
    'marketplace_messages',
    'seller_response_ratings'
  ] loop
    execute format(
      'drop policy if exists "Active marketplace accounts only" on public.%I',
      table_name
    );
    execute format(
      'create policy "Active marketplace accounts only" on public.%I as restrictive for all to authenticated using (public.marketplace_user_is_active(auth.uid())) with check (public.marketplace_user_is_active(auth.uid()))',
      table_name
    );
  end loop;
end;
$$;

drop policy if exists "Active marketplace accounts only" on storage.objects;
create policy "Active marketplace accounts only"
  on storage.objects as restrictive for all to authenticated
  using (public.marketplace_user_is_active(auth.uid()))
  with check (public.marketplace_user_is_active(auth.uid()));

revoke all on function public.marketplace_user_is_active(uuid) from public;
revoke all on function public.get_marketplace_account_status() from public;
revoke all on function public.admin_list_active_vip_members() from public;
revoke all on function public.admin_revoke_vip_subscription(uuid) from public;
revoke all on function public.admin_list_regular_users() from public;
revoke all on function public.admin_set_user_access(uuid, boolean, text) from public;

grant execute on function public.marketplace_user_is_active(uuid) to authenticated;
grant execute on function public.get_marketplace_account_status() to authenticated;
grant execute on function public.admin_list_active_vip_members() to authenticated;
grant execute on function public.admin_revoke_vip_subscription(uuid) to authenticated;
grant execute on function public.admin_list_regular_users() to authenticated;
grant execute on function public.admin_set_user_access(uuid, boolean, text) to authenticated;
