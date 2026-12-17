-- Server-side VIP listing quota.
-- A newly approved VIP subscription grants 5 listings for one year.
-- Each additional paid package is an admin-approved increase of 5.
-- Clients can read their own quota, but cannot change profile quota columns.

alter table public.profiles
  add column if not exists vip_started_at timestamptz,
  add column if not exists vip_listing_limit integer not null default 0,
  add column if not exists vip_listing_used integer not null default 0;

alter table public.profiles
  drop constraint if exists profiles_vip_listing_limit_check;
alter table public.profiles
  add constraint profiles_vip_listing_limit_check
  check (vip_listing_limit >= 0);

alter table public.profiles
  drop constraint if exists profiles_vip_listing_used_check;
alter table public.profiles
  add constraint profiles_vip_listing_used_check
  check (vip_listing_used >= 0);

-- Preserve the remaining term of already-active VIP users. Older VIP records
-- without an end date receive a fresh one-year term when this migration runs.
update public.profiles as p
set vip_until = coalesce(p.vip_until, now() + interval '1 year'),
    vip_started_at = coalesce(
      p.vip_started_at,
      coalesce(p.vip_until - interval '1 year', now())
    ),
    vip_listing_limit = greatest(p.vip_listing_limit, 5),
    vip_listing_used = greatest(
      p.vip_listing_used,
      (
        select count(*)::integer
        from public.listings as l
        where l.user_id = p.user_id
          and l.created_at >= coalesce(
            p.vip_started_at,
            coalesce(p.vip_until - interval '1 year', now())
          )
      )
    )
where p.is_vip = true
  and (p.vip_until is null or p.vip_until > now());

create or replace function public.initialize_vip_listing_quota()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.is_vip = true
     and (
       tg_op = 'INSERT'
       or old.is_vip is distinct from true
       or new.vip_until is distinct from old.vip_until
     ) then
    new.vip_started_at := now();
    new.vip_until := coalesce(new.vip_until, now() + interval '1 year');
    new.vip_listing_limit := 5;
    new.vip_listing_used := 0;
  end if;

  return new;
end;
$$;

drop trigger if exists profiles_initialize_vip_quota on public.profiles;
create trigger profiles_initialize_vip_quota
before insert or update of is_vip, vip_until
on public.profiles
for each row
execute function public.initialize_vip_listing_quota();

create or replace function public.enforce_vip_listing_quota()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  profile_is_vip boolean := false;
  profile_vip_until timestamptz;
  listing_limit integer := 0;
  listing_used integer := 0;
begin
  select
    coalesce(p.is_vip, false),
    p.vip_until,
    coalesce(p.vip_listing_limit, 0),
    coalesce(p.vip_listing_used, 0)
  into
    profile_is_vip,
    profile_vip_until,
    listing_limit,
    listing_used
  from public.profiles as p
  where p.user_id = new.user_id
  for update;

  if not found then
    raise exception 'PROFILE_NOT_FOUND: user profile is missing';
  end if;

  if profile_is_vip and (profile_vip_until is null or profile_vip_until > now()) then
    if listing_used >= listing_limit then
      raise exception 'VIP_LISTING_LIMIT: VIP listing quota has been used';
    end if;

    update public.profiles
    set vip_listing_used = vip_listing_used + 1
    where user_id = new.user_id;

    new.expires_at := null;
  end if;

  return new;
end;
$$;

drop trigger if exists listings_vip_quota_guard on public.listings;
create trigger listings_vip_quota_guard
before insert on public.listings
for each row
execute function public.enforce_vip_listing_quota();

-- Additional package of 5 listings (after payment confirmation):
-- update public.profiles
-- set vip_listing_limit = vip_listing_limit + 5
-- where user_id = '<USER_UUID>'
--   and is_vip = true
--   and vip_until > now();
--
-- Run that statement only from the trusted Supabase SQL Editor after an
-- administrator has confirmed payment. Never expose this update to app users.
