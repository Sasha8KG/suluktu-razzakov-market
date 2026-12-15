-- Shared marketplace listings.
-- Run this once in Supabase Dashboard > SQL Editor.
create table if not exists public.listings (
  id text primary key,
  user_id uuid not null references auth.users(id) on delete cascade default auth.uid(),
  title text not null check (char_length(trim(title)) > 0),
  price bigint not null check (price > 0),
  description text not null default '',
  category text not null check (category in ('electronics', 'home', 'clothing', 'transport', 'other')),
  created_at timestamptz not null default now()
);

create index if not exists listings_created_at_idx
  on public.listings (created_at desc);
create index if not exists listings_user_id_idx
  on public.listings (user_id);
create index if not exists listings_category_idx
  on public.listings (category);

alter table public.listings enable row level security;

drop policy if exists "Listings are visible to everyone" on public.listings;
create policy "Listings are visible to everyone"
  on public.listings for select
  to authenticated
  using (true);

drop policy if exists "Users can create their own listings" on public.listings;
create policy "Users can create their own listings"
  on public.listings for insert
  to authenticated
  with check (auth.uid() = user_id);

drop policy if exists "Users can update their own listings" on public.listings;
create policy "Users can update their own listings"
  on public.listings for update
  to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

drop policy if exists "Users can delete their own listings" on public.listings;
create policy "Users can delete their own listings"
  on public.listings for delete
  to authenticated
  using (auth.uid() = user_id);

grant select, insert, update, delete on public.listings to authenticated;
