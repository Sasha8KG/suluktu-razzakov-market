-- Restore the zero-argument RPC used by the administrator cabinet.
-- Reload PostgREST's schema cache after the function is deployed.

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
    select
      p.user_id,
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

revoke all on function public.admin_list_active_vip_members() from public;
grant execute on function public.admin_list_active_vip_members() to authenticated;

notify pgrst, 'reload schema';
