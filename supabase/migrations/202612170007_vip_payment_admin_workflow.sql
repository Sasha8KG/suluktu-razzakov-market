-- Secure manual VIP subscription approval workflow.
-- Subscription price is configured by marketplace administrators in migration 008.
-- Additional +5 packages are intentionally excluded until their price is set.
--
-- After applying, appoint the first administrator from Supabase SQL Editor:
-- insert into public.marketplace_admins (user_id)
-- values ('YOUR_AUTHENTICATED_USER_UUID') on conflict do nothing;
-- Find the UUID with: select id,email from auth.users where email='YOUR_LOGIN_EMAIL';

create table if not exists public.marketplace_admins (
  user_id uuid primary key references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);
alter table public.marketplace_admins enable row level security;
revoke all on public.marketplace_admins from anon, authenticated;
grant all on public.marketplace_admins to service_role;

create table if not exists public.vip_payment_requests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  request_type text not null default 'subscription' check (request_type = 'subscription'),
  amount numeric(12,2) not null check (amount > 0),
  currency text not null default 'KGS' check (currency = 'KGS'),
  payment_reference text not null default '' check (char_length(payment_reference) <= 120),
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  created_at timestamptz not null default now(),
  reviewed_at timestamptz,
  reviewed_by uuid references auth.users(id) on delete set null,
  admin_note text not null default '' check (char_length(admin_note) <= 500)
);
create index if not exists vip_payment_requests_user_created_idx
  on public.vip_payment_requests (user_id, created_at desc);
create unique index if not exists vip_payment_requests_one_pending_per_user
  on public.vip_payment_requests (user_id) where status = 'pending';

alter table public.vip_payment_requests enable row level security;
drop policy if exists "Users can read their own VIP requests" on public.vip_payment_requests;
create policy "Users can read their own VIP requests"
  on public.vip_payment_requests for select to authenticated
  using (auth.uid() = user_id);
revoke all on public.vip_payment_requests from anon, authenticated;
grant select on public.vip_payment_requests to authenticated;

create or replace function public.request_vip_subscription(p_payment_reference text default '')
returns uuid
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_user_id uuid := auth.uid();
  v_request_id uuid;
  v_amount numeric(12,2);
begin
  if v_user_id is null then raise exception 'AUTH_REQUIRED'; end if;
  if char_length(coalesce(p_payment_reference, '')) > 120 then
    raise exception 'PAYMENT_REFERENCE_TOO_LONG';
  end if;
  if not exists (select 1 from public.profiles where user_id = v_user_id) then
    raise exception 'PROFILE_NOT_FOUND';
  end if;
  select vip_price into v_amount from public.vip_payment_settings where id = 1;
  if v_amount is null or v_amount <= 0 then raise exception 'VIP_PRICE_NOT_CONFIGURED'; end if;
  insert into public.vip_payment_requests(user_id, amount, payment_reference)
  values (v_user_id, v_amount, coalesce(trim(p_payment_reference), ''))
  returning id into v_request_id;
  return v_request_id;
end;
$$;

create or replace function public.admin_list_vip_payment_requests()
returns table (
  request_id uuid, requester_id uuid, payment_reference text,
  request_status text, requested_at timestamptz, reviewed_at timestamptz,
  admin_note text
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
           r.created_at, r.reviewed_at, r.admin_note
    from public.vip_payment_requests r
    order by r.created_at asc;
end;
$$;

create or replace function public.admin_approve_vip_subscription(p_request_id uuid)
returns void
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_admin_id uuid := auth.uid();
  v_user_id uuid;
  v_status text;
  v_until timestamptz;
begin
  if v_admin_id is null or not exists (
    select 1 from public.marketplace_admins a where a.user_id = v_admin_id
  ) then raise exception 'ADMIN_REQUIRED'; end if;

  select r.user_id, r.status into v_user_id, v_status
  from public.vip_payment_requests r where r.id = p_request_id for update;
  if not found then raise exception 'VIP_REQUEST_NOT_FOUND'; end if;
  if v_status <> 'pending' then raise exception 'VIP_REQUEST_ALREADY_REVIEWED'; end if;

  select case
    when p.is_vip = true and (p.vip_until is null or p.vip_until > now())
      then greatest(coalesce(p.vip_until, now()), now()) + interval '1 year'
    else now() + interval '1 year'
  end into v_until
  from public.profiles p where p.user_id = v_user_id for update;
  if not found then raise exception 'PROFILE_NOT_FOUND'; end if;

  update public.profiles set is_vip = true, vip_until = v_until
  where user_id = v_user_id;
  update public.vip_payment_requests
  set status = 'approved', reviewed_at = now(), reviewed_by = v_admin_id
  where id = p_request_id;
end;
$$;

create or replace function public.admin_reject_vip_subscription(
  p_request_id uuid, p_admin_note text default ''
)
returns void
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare v_admin_id uuid := auth.uid();
begin
  if v_admin_id is null or not exists (
    select 1 from public.marketplace_admins a where a.user_id = v_admin_id
  ) then raise exception 'ADMIN_REQUIRED'; end if;
  if char_length(coalesce(p_admin_note, '')) > 500 then
    raise exception 'ADMIN_NOTE_TOO_LONG';
  end if;
  update public.vip_payment_requests
  set status = 'rejected', reviewed_at = now(),
      reviewed_by = v_admin_id, admin_note = coalesce(trim(p_admin_note), '')
  where id = p_request_id and status = 'pending';
  if not found then raise exception 'VIP_REQUEST_NOT_FOUND_OR_ALREADY_REVIEWED'; end if;
end;
$$;

revoke all on function public.request_vip_subscription(text) from public;
revoke all on function public.admin_list_vip_payment_requests() from public;
revoke all on function public.admin_approve_vip_subscription(uuid) from public;
revoke all on function public.admin_reject_vip_subscription(uuid, text) from public;
grant execute on function public.request_vip_subscription(text) to authenticated;
grant execute on function public.admin_list_vip_payment_requests() to authenticated;
grant execute on function public.admin_approve_vip_subscription(uuid) to authenticated;
grant execute on function public.admin_reject_vip_subscription(uuid, text) to authenticated;

comment on table public.marketplace_admins is
  'Trusted marketplace administrators. Assign members only from Supabase SQL Editor or service role.';
comment on table public.vip_payment_requests is
  'VIP subscription requests. Approval is restricted to marketplace_admins.';
