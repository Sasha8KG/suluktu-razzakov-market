-- Editable VIP payment details and secure QR image storage.
-- Requires migrations 001-007, especially marketplace_admins from 007.
-- After applying, add the first administrator using the instructions in
-- 202612170007_vip_payment_admin_workflow.sql.

create table if not exists public.vip_payment_settings (
  id smallint primary key default 1 check (id = 1),
  mbank_phone text not null default '' check (char_length(mbank_phone) <= 80),
  vip_price numeric(12,2) not null default 1000 check (vip_price > 0),
  qr_image_url text not null default '' check (char_length(qr_image_url) <= 2048),
  updated_at timestamptz not null default now()
);
insert into public.vip_payment_settings (id) values (1) on conflict (id) do nothing;

alter table public.vip_payment_settings enable row level security;
revoke all on public.vip_payment_settings from anon, authenticated;
grant select on public.vip_payment_settings to authenticated;
drop policy if exists "Authenticated users can read VIP payment settings" on public.vip_payment_settings;
create policy "Authenticated users can read VIP payment settings"
  on public.vip_payment_settings for select to authenticated using (id = 1);

create or replace function public.get_vip_payment_settings()
returns jsonb language plpgsql security definer set search_path = public, pg_temp
as $$
declare v_settings public.vip_payment_settings%rowtype;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_settings from public.vip_payment_settings where id = 1;
  return jsonb_build_object(
    'mbank_phone', coalesce(v_settings.mbank_phone, ''),
    'vip_price', v_settings.vip_price,
    'qr_image_url', coalesce(v_settings.qr_image_url, ''),
    'updated_at', v_settings.updated_at
  );
end;
$$;

create or replace function public.admin_is_marketplace_admin()
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$
  select auth.uid() is not null and exists (
    select 1 from public.marketplace_admins a where a.user_id = auth.uid()
  );
$$;

create or replace function public.admin_update_vip_payment_settings(
  p_mbank_phone text default '', p_qr_image_url text default '', p_vip_price numeric default 1000
)
returns void language plpgsql security definer set search_path = public, pg_temp
as $$
begin
  if auth.uid() is null or not public.admin_is_marketplace_admin() then raise exception 'ADMIN_REQUIRED'; end if;
  if char_length(coalesce(p_mbank_phone, '')) > 80 then raise exception 'MBANK_PHONE_TOO_LONG'; end if;
  if char_length(coalesce(p_qr_image_url, '')) > 2048 then raise exception 'QR_URL_TOO_LONG'; end if;
  if p_vip_price is null or p_vip_price <= 0 or p_vip_price > 10000000 then raise exception 'INVALID_VIP_PRICE'; end if;
  update public.vip_payment_settings
  set mbank_phone = trim(coalesce(p_mbank_phone, '')),
      qr_image_url = trim(coalesce(p_qr_image_url, '')),
      vip_price = p_vip_price,
      updated_at = now()
  where id = 1;
end;
$$;

revoke all on function public.get_vip_payment_settings() from public;
revoke all on function public.admin_is_marketplace_admin() from public;
revoke all on function public.admin_update_vip_payment_settings(text, text, numeric) from public;
grant execute on function public.get_vip_payment_settings() to authenticated;
grant execute on function public.admin_is_marketplace_admin() to authenticated;
grant execute on function public.admin_update_vip_payment_settings(text, text, numeric) to authenticated;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('vip-payment-qr', 'vip-payment-qr', true, 3145728,
        array['image/png', 'image/jpeg', 'image/webp'])
on conflict (id) do update set public = excluded.public,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "Public can read VIP payment QR" on storage.objects;
create policy "Public can read VIP payment QR" on storage.objects for select to public
  using (bucket_id = 'vip-payment-qr');

drop policy if exists "Marketplace admins can upload VIP payment QR" on storage.objects;
create policy "Marketplace admins can upload VIP payment QR" on storage.objects for insert to authenticated
  with check (bucket_id = 'vip-payment-qr' and public.admin_is_marketplace_admin());

drop policy if exists "Marketplace admins can update VIP payment QR" on storage.objects;
create policy "Marketplace admins can update VIP payment QR" on storage.objects for update to authenticated
  using (bucket_id = 'vip-payment-qr' and public.admin_is_marketplace_admin())
  with check (bucket_id = 'vip-payment-qr' and public.admin_is_marketplace_admin());

drop policy if exists "Marketplace admins can delete VIP payment QR" on storage.objects;
create policy "Marketplace admins can delete VIP payment QR" on storage.objects for delete to authenticated
  using (bucket_id = 'vip-payment-qr' and public.admin_is_marketplace_admin());

comment on table public.vip_payment_settings is
  'Editable MBank, QR and VIP subscription price; updates are admin-only.';
