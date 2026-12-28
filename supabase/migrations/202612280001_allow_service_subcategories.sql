-- Allow every listing category currently exposed by the Flutter app.
-- Earlier category constraints only included the parent "services" category,
-- which caused service subcategory listings to be rejected by PostgreSQL.
alter table public.listings
  drop constraint if exists listings_category_check;

alter table public.listings
  add constraint listings_category_check
  check (category in (
    'electronics',
    'home',
    'clothing',
    'services',
    'transport',
    'service_tamada',
    'service_event_halls',
    'service_photo_zone',
    'service_plumbing',
    'service_construction',
    'service_installation',
    'service_dismantling',
    'service_electrical',
    'service_cleaning',
    'service_catering',
    'service_transport',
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
