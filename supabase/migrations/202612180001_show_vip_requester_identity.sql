-- Show a readable account identifier in the dispatcher VIP request list.
-- Names are used when present in Auth metadata; otherwise the email is shown.
begin;

create or replace function public.admin_list_vip_payment_requests()
returns table (
  request_id uuid,
  requester_id uuid,
  requester_name text,
  requester_email text,
  payment_reference text,
  request_status text,
  requested_at timestamptz,
  reviewed_at timestamptz,
  admin_note text
)
language plpgsql security definer
set search_path = public, auth, pg_temp
as $$
begin
  if auth.uid() is null or not exists (
    select 1 from public.marketplace_admins a where a.user_id = auth.uid()
  ) then
    raise exception 'ADMIN_REQUIRED';
  end if;

  return query
    select
      r.id,
      r.user_id,
      coalesce(
        nullif(trim(u.raw_user_meta_data ->> 'full_name'), ''),
        nullif(trim(u.raw_user_meta_data ->> 'name'), ''),
        nullif(trim(u.raw_user_meta_data ->> 'display_name'), ''),
        u.email,
        'User'
      ),
      coalesce(u.email, ''),
      r.payment_reference,
      r.status,
      r.created_at,
      r.reviewed_at,
      r.admin_note
    from public.vip_payment_requests r
    join auth.users u on u.id = r.user_id
    order by r.created_at asc;
end;
$$;

revoke all on function public.admin_list_vip_payment_requests() from public;
grant execute on function public.admin_list_vip_payment_requests() to authenticated;

commit;
