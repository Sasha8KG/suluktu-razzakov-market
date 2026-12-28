-- Fix PostgreSQL RETURNS TABLE type mismatch in the VIP admin request list.
-- auth.users.email is varchar in this schema; the RPC contract declares text.
create or replace function public.admin_list_vip_payment_requests()
returns table (
  request_id uuid, requester_id uuid, payment_reference text,
  request_status text, requested_at timestamptz, reviewed_at timestamptz,
  admin_note text, requester_name text, requester_email text,
  requester_phone text, receipt_path text
)
language plpgsql security definer
set search_path = public, pg_temp
as $$
begin
  if auth.uid() is null or not exists (
    select 1 from public.marketplace_admins a where a.user_id = auth.uid()
  ) then raise exception 'ADMIN_REQUIRED'; end if;
  return query
    select r.id, r.user_id, r.payment_reference::text, r.status::text,
           r.created_at, r.reviewed_at, r.admin_note::text,
           coalesce(nullif(u.raw_user_meta_data->>'full_name',''), u.raw_user_meta_data->>'name','')::text,
           coalesce(u.email::text, ''),
           coalesce(nullif(u.raw_user_meta_data->>'phone',''), u.phone::text, ''),
           coalesce(r.receipt_path::text, '')
    from public.vip_payment_requests r
    join auth.users u on u.id = r.user_id
    order by r.created_at asc;
end;
$$;

revoke all on function public.admin_list_vip_payment_requests() from public;
grant execute on function public.admin_list_vip_payment_requests() to authenticated;
