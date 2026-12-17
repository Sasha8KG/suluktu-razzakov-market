-- Preserve VIP listing packages and used count when an active subscription
-- is extended. Reset the standard allowance only on first activation or
-- reactivation after the previous VIP term has expired.
create or replace function public.initialize_vip_listing_quota()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.is_vip = true then
    if tg_op = 'INSERT' then
      new.vip_started_at := coalesce(new.vip_started_at, now());
      new.vip_until := coalesce(new.vip_until, new.vip_started_at + interval '1 year');
      new.vip_listing_limit := 5;
      new.vip_listing_used := 0;
    elsif old.is_vip is distinct from true
       or (old.vip_until is not null and old.vip_until <= now()) then
      new.vip_started_at := now();
      new.vip_until := coalesce(new.vip_until, now() + interval '1 year');
      new.vip_listing_limit := 5;
      new.vip_listing_used := 0;
    else
      -- Extending an active VIP term must not erase purchased +5 packages.
      new.vip_started_at := coalesce(new.vip_started_at, old.vip_started_at);
      new.vip_listing_limit := greatest(
        coalesce(new.vip_listing_limit, 0),
        coalesce(old.vip_listing_limit, 0)
      );
      new.vip_listing_used := greatest(
        coalesce(new.vip_listing_used, 0),
        coalesce(old.vip_listing_used, 0)
      );
      if new.vip_until is null and old.vip_until is not null then
        new.vip_until := old.vip_until;
      end if;
    end if;
  end if;

  return new;
end;
$$;
