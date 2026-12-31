-- Admin-only, read-only access to marketplace conversations.
-- Every opened conversation is recorded for accountability.

create table if not exists public.marketplace_admin_conversation_access_log (
  id bigint generated always as identity primary key,
  admin_user_id uuid not null references auth.users(id),
  conversation_id uuid not null,
  opened_at timestamptz not null default now()
);

alter table public.marketplace_admin_conversation_access_log enable row level security;
revoke all on public.marketplace_admin_conversation_access_log from anon, authenticated;

create or replace function public.admin_list_marketplace_conversations()
returns table (
  conversation_id uuid,
  listing_id text,
  listing_title text,
  buyer_id uuid,
  buyer_name text,
  buyer_email text,
  buyer_is_vip boolean,
  seller_id uuid,
  seller_name text,
  seller_email text,
  seller_is_vip boolean,
  last_message text,
  last_sender_id uuid,
  last_message_at timestamptz,
  conversation_created_at timestamptz
)
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
begin
  if auth.uid() is null or not public.admin_is_marketplace_admin() then
    raise exception 'ADMIN_REQUIRED';
  end if;

  return query
    select
      c.id,
      c.listing_id,
      coalesce(l.title, ''),
      c.buyer_id,
      coalesce(nullif(trim(b.raw_user_meta_data ->> 'full_name'), ''),
               nullif(trim(b.raw_user_meta_data ->> 'name'), ''),
               nullif(trim(b.raw_user_meta_data ->> 'display_name'), ''),
               b.email::text, 'User'),
      coalesce(b.email::text, ''),
      coalesce(bp.is_vip, false) and (bp.vip_until is null or bp.vip_until > now()),
      c.seller_id,
      coalesce(nullif(trim(s.raw_user_meta_data ->> 'full_name'), ''),
               nullif(trim(s.raw_user_meta_data ->> 'name'), ''),
               nullif(trim(s.raw_user_meta_data ->> 'display_name'), ''),
               s.email::text, 'User'),
      coalesce(s.email::text, ''),
      coalesce(sp.is_vip, false) and (sp.vip_until is null or sp.vip_until > now()),
      coalesce(last_msg.body, ''),
      last_msg.sender_id,
      last_msg.created_at,
      c.created_at
    from public.marketplace_conversations c
    left join public.listings l on l.id = c.listing_id
    join auth.users b on b.id = c.buyer_id
    join auth.users s on s.id = c.seller_id
    left join public.profiles bp on bp.user_id = c.buyer_id
    left join public.profiles sp on sp.user_id = c.seller_id
    left join lateral (
      select m.body, m.sender_id, m.created_at
      from public.marketplace_messages m
      where m.conversation_id = c.id
      order by m.created_at desc, m.id desc
      limit 1
    ) last_msg on true
    order by coalesce(last_msg.created_at, c.created_at) desc;
end;
$$;

create or replace function public.admin_read_marketplace_conversation(p_conversation_id uuid)
returns table (
  message_id uuid,
  sender_id uuid,
  sender_name text,
  body text,
  created_at timestamptz
)
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
begin
  if auth.uid() is null or not public.admin_is_marketplace_admin() then
    raise exception 'ADMIN_REQUIRED';
  end if;

  if not exists (
    select 1 from public.marketplace_conversations c
    where c.id = p_conversation_id
  ) then
    raise exception 'CONVERSATION_NOT_FOUND';
  end if;

  insert into public.marketplace_admin_conversation_access_log(admin_user_id, conversation_id)
  values (auth.uid(), p_conversation_id);

  return query
    select
      m.id,
      m.sender_id,
      coalesce(nullif(trim(u.raw_user_meta_data ->> 'full_name'), ''),
               nullif(trim(u.raw_user_meta_data ->> 'name'), ''),
               nullif(trim(u.raw_user_meta_data ->> 'display_name'), ''),
               u.email::text, 'User'),
      m.body,
      m.created_at
    from public.marketplace_messages m
    join auth.users u on u.id = m.sender_id
    where m.conversation_id = p_conversation_id
    order by m.created_at, m.id;
end;
$$;

revoke all on function public.admin_list_marketplace_conversations() from public;
revoke all on function public.admin_read_marketplace_conversation(uuid) from public;
grant execute on function public.admin_list_marketplace_conversations() to authenticated;
grant execute on function public.admin_read_marketplace_conversation(uuid) to authenticated;

notify pgrst, 'reload schema';
