-- Permanently delete a non-admin user account from Supabase Auth.
-- Related rows are handled only by the foreign-key rules already defined by the project.
-- The function refuses to delete the caller or any registered marketplace administrator.

create or replace function public.admin_delete_user(p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
begin
  if auth.uid() is null or not public.admin_is_marketplace_admin() then
    raise exception 'ADMIN_REQUIRED';
  end if;

  if p_user_id is null
     or p_user_id = auth.uid()
     or exists (
       select 1
       from public.marketplace_admins a
       where a.user_id = p_user_id
     ) then
    raise exception 'CANNOT_DELETE_ADMIN';
  end if;

  if not exists (select 1 from auth.users u where u.id = p_user_id) then
    raise exception 'USER_NOT_FOUND';
  end if;

  delete from auth.users where id = p_user_id;
end;
$$;

revoke all on function public.admin_delete_user(uuid) from public;
grant execute on function public.admin_delete_user(uuid) to authenticated;

notify pgrst, 'reload schema';
