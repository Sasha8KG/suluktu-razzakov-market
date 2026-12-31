-- Require a reason for VIP revocation and account deletion.
-- Store a minimal moderation audit trail before any irreversible account deletion.

create table if not exists public.marketplace_admin_action_log (
  id bigint generated always as identity primary key,
  actor_user_id uuid not null references auth.users(id),
  target_user_id uuid not null,
  target_name text not null default '',
  target_email text not null default '',
  action text not null check (action in ('vip_revoked', 'user_deleted')),
  reason text not null check (char_length(trim(reason)) between 3 and 500),
  created_at timestamptz not null default now()
);
alter table public.marketplace_admin_action_log enable row level security;
revoke all on public.marketplace_admin_action_log from anon, authenticated;

drop function if exists public.admin_revoke_vip_subscription(uuid);
create or replace function public.admin_revoke_vip_subscription(
  p_user_id uuid,
  p_reason text
)
returns void
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_reason text := trim(coalesce(p_reason, ''));
  v_name text;
  v_email text;
begin
  if auth.uid() is null or not public.admin_is_marketplace_admin() then
    raise exception 'ADMIN_REQUIRED';
  end if;
  if p_user_id is null or p_user_id = auth.uid()
     or exists (select 1 from public.marketplace_admins a where a.user_id = p_user_id) then
    raise exception 'CANNOT_CHANGE_ADMIN_VIP';
  end if;
  if char_length(v_reason) < 3 or char_length(v_reason) > 500 then
    raise exception 'MODERATION_REASON_REQUIRED';
  end if;

  select
    coalesce(nullif(trim(u.raw_user_meta_data ->> 'full_name'), ''),
             nullif(trim(u.raw_user_meta_data ->> 'name'), ''),
             nullif(trim(u.raw_user_meta_data ->> 'display_name'), ''), 'User'),
    coalesce(u.email::text, '')
  into v_name, v_email
  from auth.users u
  where u.id = p_user_id;

  update public.profiles
  set is_vip = false, vip_until = now()
  where user_id = p_user_id;
  if not found then
    raise exception 'PROFILE_NOT_FOUND';
  end if;

  update public.listings
  set expires_at = coalesce(expires_at, now() + interval '20 days')
  where user_id = p_user_id
    and (expires_at is null or expires_at > now());

  insert into public.marketplace_admin_action_log(
    actor_user_id, target_user_id, target_name, target_email, action, reason
  ) values (
    auth.uid(), p_user_id, coalesce(v_name, ''), coalesce(v_email, ''),
    'vip_revoked', v_reason
  );
end;
$$;

drop function if exists public.admin_delete_user(uuid);
create or replace function public.admin_delete_user(
  p_user_id uuid,
  p_reason text
)
returns void
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_reason text := trim(coalesce(p_reason, ''));
  v_name text;
  v_email text;
begin
  if auth.uid() is null or not public.admin_is_marketplace_admin() then
    raise exception 'ADMIN_REQUIRED';
  end if;

  if p_user_id is null or p_user_id = auth.uid()
     or exists (
       select 1 from public.marketplace_admins a where a.user_id = p_user_id
     ) then
    raise exception 'CANNOT_DELETE_ADMIN';
  end if;

  if char_length(v_reason) < 3 or char_length(v_reason) > 500 then
    raise exception 'MODERATION_REASON_REQUIRED';
  end if;

  select
    coalesce(nullif(trim(u.raw_user_meta_data ->> 'full_name'), ''),
             nullif(trim(u.raw_user_meta_data ->> 'name'), ''),
             nullif(trim(u.raw_user_meta_data ->> 'display_name'), ''), 'User'),
    coalesce(u.email::text, '')
  into v_name, v_email
  from auth.users u
  where u.id = p_user_id;

  if not found then
    raise exception 'USER_NOT_FOUND';
  end if;

  insert into public.marketplace_admin_action_log(
    actor_user_id, target_user_id, target_name, target_email, action, reason
  ) values (
    auth.uid(), p_user_id, coalesce(v_name, ''), coalesce(v_email, ''),
    'user_deleted', v_reason
  );

  delete from auth.users where id = p_user_id;
end;
$$;

revoke all on function public.admin_revoke_vip_subscription(uuid, text) from public;
revoke all on function public.admin_delete_user(uuid, text) from public;
grant execute on function public.admin_revoke_vip_subscription(uuid, text) to authenticated;
grant execute on function public.admin_delete_user(uuid, text) to authenticated;

notify pgrst, 'reload schema';
