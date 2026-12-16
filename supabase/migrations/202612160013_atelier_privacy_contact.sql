create function atelier_internal.privacy_contact(p_id uuid) returns text language plpgsql security definer set search_path='' as $$
declare address text;
begin
 if not atelier_internal.mfa_ok() or not exists(select 1 from public.atelier_admins where user_id=auth.uid()) then raise exception 'Accès administration requis';end if;
 select u.email into address from public.atelier_privacy_requests r join auth.users u on u.id=r.user_id where r.id=p_id;
 return address;
end $$;
revoke all on function atelier_internal.privacy_contact(uuid) from public,anon,authenticated;
grant execute on function atelier_internal.privacy_contact(uuid) to authenticated;
create function public.atelier_privacy_contact(p_id uuid) returns text language sql security invoker set search_path='' as $$select atelier_internal.privacy_contact(p_id)$$;
revoke all on function public.atelier_privacy_contact(uuid) from public,anon,authenticated;
grant execute on function public.atelier_privacy_contact(uuid) to authenticated;