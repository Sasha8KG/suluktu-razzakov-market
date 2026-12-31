-- Expose only the active VIP status for seller IDs already visible on public listings.
-- The profiles table remains private; no names, contacts, or other profile fields are exposed.
create or replace function public.get_public_vip_seller_ids(p_seller_ids uuid[])
returns table (seller_id uuid)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select p.user_id
  from public.profiles p
  where p.user_id = any(coalesce(p_seller_ids, array[]::uuid[]))
    and p.is_vip = true
    and (p.vip_until is null or p.vip_until > now());
$$;

revoke all on function public.get_public_vip_seller_ids(uuid[]) from public;
grant execute on function public.get_public_vip_seller_ids(uuid[]) to anon, authenticated;
