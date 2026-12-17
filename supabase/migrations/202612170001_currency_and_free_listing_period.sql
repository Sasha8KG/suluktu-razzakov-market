-- Enforce one free listing per user in each rolling 20-day period.
-- VIP users are governed by the separate VIP quota rules.
alter table public.listings
  add column if not exists currency text not null default 'KGS';

alter table public.listings
  alter column price type numeric using price::numeric;

alter table public.profiles
  add column if not exists free_listing_last_published_at timestamptz;

create or replace function public.enforce_free_listing_period()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  vip_active boolean := false;
  last_free timestamptz;
begin
  if tg_op <> 'INSERT' then
    return new;
  end if;

  select coalesce(is_vip, false) and (vip_until is null or vip_until > now())
    into vip_active
  from public.profiles
  where user_id = new.user_id;

  if coalesce(vip_active, false) then
    return new;
  end if;

  select free_listing_last_published_at
    into last_free
  from public.profiles
  where user_id = new.user_id
  for update;

  if last_free is not null and last_free > now() - interval '20 days' then
    raise exception 'FREE_LISTING_LIMIT: one free listing is allowed every 20 days';
  end if;

  update public.profiles
    set free_listing_last_published_at = now()
  where user_id = new.user_id;

  return new;
end;
$$;

drop trigger if exists listings_free_period_guard on public.listings;
create trigger listings_free_period_guard
before insert on public.listings
for each row execute function public.enforce_free_listing_period();

alter table public.listings
  drop constraint if exists listings_currency_check;
alter table public.listings
  add constraint listings_currency_check check (currency in ('KGS', 'USD'));
