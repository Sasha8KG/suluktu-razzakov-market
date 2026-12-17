-- Public contact phone displayed on each listing.
-- Apply after migrations 001-005 in Supabase SQL Editor.
alter table public.listings
  add column if not exists seller_phone text not null default '';

alter table public.listings
  drop constraint if exists listings_seller_phone_length_check;

alter table public.listings
  add constraint listings_seller_phone_length_check
  check (char_length(seller_phone) <= 40);
