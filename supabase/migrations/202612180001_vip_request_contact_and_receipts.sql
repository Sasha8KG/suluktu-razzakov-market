-- VIP request contact details and mandatory private payment receipts.
begin;

alter table public.vip_payment_requests
  add column if not exists receipt_path text;

-- Remove the previous one-argument RPC to avoid overload ambiguity.
drop function if exists public.request_vip_subscription(text);

create or replace function public.request_vip_subscription(
  p_payment_reference text default '',
  p_receipt_path text default ''
)
returns uuid
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_user_id uuid := auth.uid();
  v_request_id uuid;
  v_amount numeric(12,2);
  v_path text := trim(coalesce(p_receipt_path, ''));
begin
  if v_user_id is null then raise exception 'AUTH_REQUIRED'; end if;
  if char_length(coalesce(p_payment_reference, '')) > 120 then
    raise exception 'PAYMENT_REFERENCE_TOO_LONG';
  end if;
  if v_path = '' or split_part(v_path, '/', 1) <> v_user_id::text
     or v_path !~ '\.(jpg|jpeg|png|webp|pdf)$' then
    raise exception 'VALID_PAYMENT_RECEIPT_REQUIRED';
  end if;
  insert into public.profiles (user_id) values (v_user_id)
  on conflict (user_id) do nothing;
  select vip_price into v_amount from public.vip_payment_settings where id = 1;
  if v_amount is null or v_amount <= 0 then raise exception 'VIP_PRICE_NOT_CONFIGURED'; end if;
  insert into public.vip_payment_requests(user_id, amount, payment_reference, receipt_path)
  values (v_user_id, v_amount, coalesce(trim(p_payment_reference), ''), v_path)
  returning id into v_request_id;
  return v_request_id;
end;
$$;

-- PostgreSQL cannot change a function's RETURNS TABLE shape with CREATE OR REPLACE.
drop function if exists public.admin_list_vip_payment_requests();

create function public.admin_list_vip_payment_requests()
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
    select r.id, r.user_id, r.payment_reference, r.status,
           r.created_at, r.reviewed_at, r.admin_note,
           coalesce(nullif(u.raw_user_meta_data->>'full_name',''), u.raw_user_meta_data->>'name',''),
           coalesce(u.email,''),
           coalesce(nullif(u.raw_user_meta_data->>'phone',''), u.phone,''),
           coalesce(r.receipt_path,'')
    from public.vip_payment_requests r
    join auth.users u on u.id = r.user_id
    order by r.created_at asc;
end;
$$;

revoke all on function public.request_vip_subscription(text) from public;
revoke all on function public.request_vip_subscription(text, text) from public;
grant execute on function public.request_vip_subscription(text, text) to authenticated;
revoke all on function public.admin_list_vip_payment_requests() from public;
grant execute on function public.admin_list_vip_payment_requests() to authenticated;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('vip-payment-receipts', 'vip-payment-receipts', false, 10485760,
        array['image/jpeg','image/png','image/webp','application/pdf'])
on conflict (id) do update set public = false, file_size_limit = 10485760,
  allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "Users upload own VIP payment receipts" on storage.objects;
create policy "Users upload own VIP payment receipts"
  on storage.objects for insert to authenticated
  with check (bucket_id = 'vip-payment-receipts'
    and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "Marketplace admins read VIP payment receipts" on storage.objects;
create policy "Marketplace admins read VIP payment receipts"
  on storage.objects for select to authenticated
  using (bucket_id = 'vip-payment-receipts'
    and public.admin_is_marketplace_admin());

commit;
