-- Unlimited VIP listing quota and private seller messaging.
-- Apply once in Supabase SQL Editor after the existing marketplace migrations.

create or replace function public.enforce_vip_listing_quota()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  profile_is_vip boolean := false;
  profile_vip_until timestamptz;
begin
  select coalesce(p.is_vip, false), p.vip_until
    into profile_is_vip, profile_vip_until
    from public.profiles p
   where p.user_id = new.user_id
   for update;

  if not found then
    raise exception 'PROFILE_NOT_FOUND: user profile is missing';
  end if;

  if profile_is_vip and (profile_vip_until is null or profile_vip_until > now()) then
    new.expires_at := null;
  end if;
  return new;
end;
$$;

create table if not exists public.marketplace_conversations (
  id uuid primary key default gen_random_uuid(),
  listing_id text not null references public.listings(id) on delete cascade,
  buyer_id uuid not null references auth.users(id) on delete cascade,
  seller_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  constraint marketplace_conversations_distinct_users check (buyer_id <> seller_id),
  constraint marketplace_conversations_listing_buyer_unique unique (listing_id, buyer_id)
);
create index if not exists marketplace_conversations_seller_idx
  on public.marketplace_conversations(seller_id, created_at desc);

create table if not exists public.marketplace_messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.marketplace_conversations(id) on delete cascade,
  sender_id uuid not null references auth.users(id) on delete cascade,
  body text not null check (char_length(trim(body)) between 1 and 4000),
  created_at timestamptz not null default now()
);
create index if not exists marketplace_messages_conversation_created_idx
  on public.marketplace_messages(conversation_id, created_at);

create table if not exists public.seller_response_ratings (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.marketplace_conversations(id) on delete cascade,
  seller_id uuid not null references auth.users(id) on delete cascade,
  reviewer_id uuid not null references auth.users(id) on delete cascade,
  rating smallint not null check (rating between 1 and 5),
  created_at timestamptz not null default now(),
  constraint seller_response_ratings_unique unique (conversation_id, reviewer_id),
  constraint seller_response_ratings_distinct_users check (seller_id <> reviewer_id)
);

alter table public.marketplace_conversations enable row level security;
alter table public.marketplace_messages enable row level security;
alter table public.seller_response_ratings enable row level security;

drop policy if exists "Conversation participants can read" on public.marketplace_conversations;
create policy "Conversation participants can read"
  on public.marketplace_conversations for select to authenticated
  using (auth.uid() = buyer_id or auth.uid() = seller_id);

drop policy if exists "Buyers can start a conversation for a listing" on public.marketplace_conversations;
create policy "Buyers can start a conversation for a listing"
  on public.marketplace_conversations for insert to authenticated
  with check (
    auth.uid() = buyer_id
    and buyer_id <> seller_id
    and exists (
      select 1 from public.listings l
      where l.id = listing_id and l.user_id = seller_id
    )
  );

drop policy if exists "Conversation participants can read messages" on public.marketplace_messages;
create policy "Conversation participants can read messages"
  on public.marketplace_messages for select to authenticated
  using (exists (
    select 1 from public.marketplace_conversations c
    where c.id = conversation_id and auth.uid() in (c.buyer_id, c.seller_id)
  ));

drop policy if exists "Participants can send messages" on public.marketplace_messages;
create policy "Participants can send messages"
  on public.marketplace_messages for insert to authenticated
  with check (
    sender_id = auth.uid()
    and exists (
      select 1 from public.marketplace_conversations c
      where c.id = conversation_id and auth.uid() in (c.buyer_id, c.seller_id)
    )
  );

drop policy if exists "Conversation participants can read their rating" on public.seller_response_ratings;
create policy "Conversation participants can read their rating"
  on public.seller_response_ratings for select to authenticated
  using (
    reviewer_id = auth.uid()
    or exists (
      select 1 from public.marketplace_conversations c
      where c.id = conversation_id and c.seller_id = auth.uid()
    )
  );

drop policy if exists "Buyers can rate a seller in their conversation" on public.seller_response_ratings;
create policy "Buyers can rate a seller in their conversation"
  on public.seller_response_ratings for insert to authenticated
  with check (
    reviewer_id = auth.uid()
    and exists (
      select 1 from public.marketplace_conversations c
      where c.id = conversation_id
        and c.buyer_id = auth.uid()
        and c.seller_id = seller_response_ratings.seller_id
    )
  );

drop policy if exists "Buyers can update their own seller rating" on public.seller_response_ratings;
create policy "Buyers can update their own seller rating"
  on public.seller_response_ratings for update to authenticated
  using (reviewer_id = auth.uid())
  with check (
    reviewer_id = auth.uid()
    and exists (
      select 1 from public.marketplace_conversations c
      where c.id = conversation_id
        and c.buyer_id = auth.uid()
        and c.seller_id = seller_response_ratings.seller_id
    )
  );

grant select, insert on public.marketplace_conversations to authenticated;
grant select, insert on public.marketplace_messages to authenticated;
grant select, insert, update on public.seller_response_ratings to authenticated;

create or replace function public.get_seller_response_stats(p_seller_id uuid)
returns table (average_response_minutes numeric, response_count integer)
language sql
stable
security definer
set search_path = public
as $$
  with buyer_messages as (
    select c.id as conversation_id,
           m.created_at as buyer_at,
           lead(m.created_at) over (partition by c.id order by m.created_at) as next_buyer_at
    from public.marketplace_conversations c
    join public.marketplace_messages m on m.conversation_id = c.id
    where c.seller_id = p_seller_id and m.sender_id = c.buyer_id
  ), replies as (
    select b.buyer_at,
      (
        select min(sm.created_at)
        from public.marketplace_messages sm
        where sm.conversation_id = b.conversation_id
          and sm.sender_id = p_seller_id
          and sm.created_at > b.buyer_at
          and (b.next_buyer_at is null or sm.created_at < b.next_buyer_at)
      ) as seller_at
    from buyer_messages b
  )
  select coalesce(round(avg(extract(epoch from (seller_at - buyer_at)) / 60)::numeric, 1), 0),
         count(seller_at)::integer
  from replies;
$$;

create or replace function public.get_seller_response_rating(p_seller_id uuid)
returns table (average_rating numeric, rating_count integer)
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(round(avg(r.rating)::numeric, 2), 0), count(r.id)::integer
  from public.seller_response_ratings r
  where r.seller_id = p_seller_id;
$$;

revoke all on function public.get_seller_response_stats(uuid) from public;
revoke all on function public.get_seller_response_rating(uuid) from public;
grant execute on function public.get_seller_response_stats(uuid) to anon, authenticated;
grant execute on function public.get_seller_response_rating(uuid) to anon, authenticated;
