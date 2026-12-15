-- Server-side enforcement for listing photo limits and ownership.
-- Free users: at most 1 photo per listing. Active VIP users: at most 5.
-- A photo URL must point to the current owner's folder in listing-photos.

create or replace function public.enforce_listing_photo_rules()
returns trigger
language plpgsql
security definer
set search_path = public, storage
as $$
declare
  vip_active boolean := false;
  photo_limit integer := 1;
  photo_url text;
  object_path text;
begin
  if auth.uid() is not null and auth.uid() <> new.user_id then
    raise exception 'You may only publish listings for your own account.';
  end if;

  select coalesce(p.is_vip, false)
         and (p.vip_until is null or p.vip_until > now())
    into vip_active
    from public.profiles p
   where p.user_id = new.user_id;

  if coalesce(vip_active, false) then
    photo_limit := 5;
  end if;

  if coalesce(array_length(new.photo_urls, 1), 0) > photo_limit then
    raise exception 'Photo limit exceeded. Your account may upload up to % photos per listing.', photo_limit;
  end if;

  foreach photo_url in array coalesce(new.photo_urls, '{}'::text[]) loop
    if photo_url !~ '/storage/v1/object/public/listing-photos/' then
      raise exception 'Listing photos must use the listing-photos storage bucket.';
    end if;

    object_path := split_part(photo_url, '/storage/v1/object/public/listing-photos/', 2);
    if object_path = '' or split_part(object_path, '/', 1) <> new.user_id::text then
      raise exception 'You may only attach photos uploaded to your own account folder.';
    end if;
  end loop;

  return new;
end;
$$;

drop trigger if exists enforce_listing_photo_rules on public.listings;
create trigger enforce_listing_photo_rules
before insert or update of photo_urls, user_id
on public.listings
for each row execute function public.enforce_listing_photo_rules();

-- Keep the VIP profile private; users can only read their own VIP state.
alter table public.profiles enable row level security;
drop policy if exists "Users can read their own profile" on public.profiles;
create policy "Users can read their own profile"
  on public.profiles for select
  to authenticated
  using (auth.uid() = user_id);

grant select on public.profiles to authenticated;
