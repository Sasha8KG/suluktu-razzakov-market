-- A buyer may rate a seller only after the seller has replied in that conversation.
-- This is enforced by RLS as well as by the app UI, so direct API requests cannot bypass it.

drop policy if exists "Buyers can rate a seller in their conversation"
  on public.seller_response_ratings;

create policy "Buyers can rate a seller after seller reply"
  on public.seller_response_ratings for insert to authenticated
  with check (
    reviewer_id = auth.uid()
    and exists (
      select 1
      from public.marketplace_conversations c
      where c.id = conversation_id
        and c.buyer_id = auth.uid()
        and c.seller_id = seller_response_ratings.seller_id
        and exists (
          select 1
          from public.marketplace_messages m
          where m.conversation_id = c.id
            and m.sender_id = c.seller_id
        )
    )
  );

drop policy if exists "Buyers can update their own seller rating"
  on public.seller_response_ratings;

create policy "Buyers can update their own seller rating after seller reply"
  on public.seller_response_ratings for update to authenticated
  using (
    reviewer_id = auth.uid()
    and exists (
      select 1
      from public.marketplace_conversations c
      where c.id = conversation_id
        and c.buyer_id = auth.uid()
        and c.seller_id = seller_response_ratings.seller_id
        and exists (
          select 1
          from public.marketplace_messages m
          where m.conversation_id = c.id
            and m.sender_id = c.seller_id
        )
    )
  )
  with check (
    reviewer_id = auth.uid()
    and exists (
      select 1
      from public.marketplace_conversations c
      where c.id = conversation_id
        and c.buyer_id = auth.uid()
        and c.seller_id = seller_response_ratings.seller_id
        and exists (
          select 1
          from public.marketplace_messages m
          where m.conversation_id = c.id
            and m.sender_id = c.seller_id
        )
    )
  );
