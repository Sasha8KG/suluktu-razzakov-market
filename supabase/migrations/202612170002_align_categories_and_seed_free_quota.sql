-- Align the database category constraint with all categories exposed by the app.
-- Also seed the free-listing cooldown from existing listings when this migration
-- is applied to a database that already contains users and listings.

alter table public.listings
  drop constraint if exists listings_category_check;

alter table public.listings
  add constraint listings_category_check
  check (category in (
    'electronics',
    'home',
    'clothing',
    'transport',
    'services',
    'food',
    'realEstate',
    'construction',
    'beauty',
    'education',
    'agriculture',
    'kids',
    'sports',
    'animals',
    'furniture',
    'other'
  ));

-- Existing non-VIP users must not receive a fresh free listing immediately
-- just because the cooldown column was introduced after their last listing.
with latest_listings as (
  select user_id, max(created_at) as last_published_at
  from public.listings
  group by user_id
)
update public.profiles as p
set free_listing_last_published_at = latest_listings.last_published_at
from latest_listings
where latest_listings.user_id = p.user_id
  and not (
    p.is_vip = true
    and (p.vip_until is null or p.vip_until > now())
  )
  and (
    p.free_listing_last_published_at is null
    or p.free_listing_last_published_at < latest_listings.last_published_at
  );

create index if not exists listings_expires_at_idx
  on public.listings (expires_at);
