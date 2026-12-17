-- Backfill profiles for accounts that existed before the profile trigger was installed.
-- Also make VIP request submission self-healing for older accounts.
begin;

insert into public.profiles (user_id)
select id from auth.users
on conflict (user_id) do nothing;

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
  insert into public.profiles (user_id) values (v_user_id)
  on conflict (user_id) do nothing;
  select vip_price into v_amount from public.vip_payment_settings where id = 1;
  if v_amount is null or v_amount <= 0 then raise exception 'VIP_PRICE_NOT_CONFIGURED'; end if;
  insert into public.vip_payment_requests(user_id, amount, payment_reference)
  values (v_user_id, v_amount, coalesce(trim(p_payment_reference), ''))
  returning id into v_request_id;
  return v_request_id;
end;
$$;

revoke all on function public.request_vip_subscription(text) from public;
grant execute on function public.request_vip_subscription(text) to authenticated;

commit;
