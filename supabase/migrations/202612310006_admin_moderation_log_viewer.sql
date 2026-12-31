-- Admin-only read access to moderation audit entries.
create or replace function public.admin_list_moderation_actions()
returns table (
  id bigint,
  actor_name text,
  actor_email text,
  target_user_id uuid,
  target_name text,
  target_email text,
  action text,
  reason text,
  created_at timestamptz
)
language plpgsql
stable
security definer
set search_path = public, auth, pg_temp
as $$
begin
  if auth.uid() is null or not public.admin_is_marketplace_admin() then
    raise exception 'ADMIN_REQUIRED';
  end if;

  return query
  select
    log.id,
    coalesce(
      nullif(trim(actor.raw_user_meta_data ->> 'full_name'), ''),
      nullif(trim(actor.raw_user_meta_data ->> 'name'), ''),
      nullif(trim(actor.raw_user_meta_data ->> 'display_name'), ''),
      'Administrator'
    )::text,
    coalesce(actor.email::text, ''),
    log.target_user_id,
    coalesce(nullif(log.target_name, ''), 'User'),
    coalesce(log.target_email, ''),
    log.action,
    log.reason,
    log.created_at
  from public.marketplace_admin_action_log log
  left join auth.users actor on actor.id = log.actor_user_id
  order by log.created_at desc
  limit 500;
end;
$$;

revoke all on function public.admin_list_moderation_actions() from public;
grant execute on function public.admin_list_moderation_actions() to authenticated;

notify pgrst, 'reload schema';
