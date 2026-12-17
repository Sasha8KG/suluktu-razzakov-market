-- Defense in depth: a published listing cannot be moved to another
-- category by bypassing the app's subject-change warning and calling the API.
-- Apply after migrations 001-005 in Supabase SQL Editor.

create or replace function public.prevent_listing_category_change()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.category is distinct from old.category then
    raise exception using
      errcode = 'P0001',
      message = 'LISTING_CATEGORY_IMMUTABLE: create a new listing for a different subject';
  end if;

  return new;
end;
$$;

drop trigger if exists listings_prevent_category_change on public.listings;
create trigger listings_prevent_category_change
before update of category on public.listings
for each row
execute function public.prevent_listing_category_change();
