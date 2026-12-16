-- Account privacy center and optional authenticator security.
create function atelier_internal.mfa_ok() returns boolean language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and (coalesce(auth.jwt()->>'aal','')='aal2' or not exists(select 1 from auth.mfa_factors where user_id=auth.uid() and status='verified'))
$$;
revoke all on function atelier_internal.mfa_ok() from public,anon,authenticated;
grant execute on function atelier_internal.mfa_ok() to authenticated;
create table public.atelier_account_preferences (
 user_id uuid primary key references public.atelier_accounts(user_id),
 marketing_opt_in boolean not null default false,
 updated_at timestamptz not null default now()
);
alter table public.atelier_account_preferences enable row level security;
revoke all on public.atelier_account_preferences from public,anon,authenticated;
grant select on public.atelier_account_preferences to authenticated;
grant insert(user_id,marketing_opt_in),update(marketing_opt_in) on public.atelier_account_preferences to authenticated;
create policy pref_own on public.atelier_account_preferences for select to authenticated using(user_id=(select auth.uid()));
create policy pref_add on public.atelier_account_preferences for insert to authenticated with check(user_id=(select auth.uid()));
create policy pref_edit on public.atelier_account_preferences for update to authenticated using(user_id=(select auth.uid())) with check(user_id=(select auth.uid()));
create trigger pref_timestamp before update on public.atelier_account_preferences for each row execute function atelier_internal.settlement_timestamp();
create table public.atelier_privacy_requests (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references auth.users(id),
 kind text not null check(kind in ('access','rectification','erasure','portability','restriction','objection','support')),
 description text not null default '' check(length(description)<=3000),
 status text not null default 'received' check(status in ('received','processing','answered')),
 response text check(response is null or length(response)<=4000),
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create unique index privacy_one_open on public.atelier_privacy_requests(user_id,kind) where status<>'answered';
create index privacy_queue on public.atelier_privacy_requests(status,created_at);
alter table public.atelier_privacy_requests enable row level security;
revoke all on public.atelier_privacy_requests from public,anon,authenticated;
grant select on public.atelier_privacy_requests to authenticated;
grant insert(user_id,kind,description) on public.atelier_privacy_requests to authenticated;
create policy privacy_read on public.atelier_privacy_requests for select to authenticated using(user_id=(select auth.uid()) or exists(select 1 from public.atelier_admins where user_id=(select auth.uid())));
create policy privacy_add on public.atelier_privacy_requests for insert to authenticated with check(user_id=(select auth.uid()) and status='received');
create function atelier_internal.privacy_alert() returns trigger language plpgsql security definer set search_path='' as $$
declare a record;
begin
 for a in select user_id from public.atelier_admins loop
 perform atelier_internal.emit_notification(a.user_id,'privacy_admin','Nouvelle demande de compte','Une demande confidentielle est à traiter dans Administration.');
 end loop;return new;
end $$;
revoke all on function atelier_internal.privacy_alert() from public,anon,authenticated;
create trigger privacy_alert after insert on public.atelier_privacy_requests for each row execute function atelier_internal.privacy_alert();
create function atelier_internal.privacy_respond(p_id uuid,p_status text,p_response text) returns void language plpgsql security definer set search_path='' as $$
declare uid uuid;
begin
 if not atelier_internal.mfa_ok() or not exists(select 1 from public.atelier_admins where user_id=auth.uid()) then raise exception 'Accès administration requis';end if;
 if p_status not in ('processing','answered') or length(btrim(coalesce(p_response,''))) not between 5 and 4000 then raise exception 'Réponse et statut requis';end if;
 update public.atelier_privacy_requests set status=p_status,response=p_response,updated_at=now() where id=p_id and status<>'answered' returning user_id into uid;
 if uid is null then raise exception 'Demande indisponible';end if;
 perform atelier_internal.emit_notification(uid,'privacy_update','Réponse Atelier','Une réponse à votre demande de compte est disponible.');
end $$;
revoke all on function atelier_internal.privacy_respond(uuid,text,text) from public,anon,authenticated;
grant execute on function atelier_internal.privacy_respond(uuid,text,text) to authenticated;
create function public.atelier_privacy_respond(p_id uuid,p_status text,p_response text) returns void language sql security invoker set search_path='' as $$select atelier_internal.privacy_respond(p_id,p_status,p_response)$$;
revoke all on function public.atelier_privacy_respond(uuid,text,text) from public,anon,authenticated;
grant execute on function public.atelier_privacy_respond(uuid,text,text) to authenticated;
-- Restrictive policies apply on top of existing ownership policies. Public anonymous listings remain public.
do $$declare t record;begin
 for t in select tablename from pg_tables where schemaname='public' and tablename like 'atelier\_%' escape '\' and rowsecurity loop
 execute format('create policy atelier_mfa_guard on public.%I as restrictive for all to authenticated using ((select atelier_internal.mfa_ok())) with check ((select atelier_internal.mfa_ok()))',t.tablename);
 end loop;
end$$;
create policy atelier_mfa_storage_guard on storage.objects as restrictive for all to authenticated using(bucket_id not in ('atelier-project-media','atelier-job-documents') or (select atelier_internal.mfa_ok())) with check(bucket_id not in ('atelier-project-media','atelier-job-documents') or (select atelier_internal.mfa_ok()));
-- Guard existing privileged user RPC implementations in their non-exposed schema.
do $$declare f record; definition text;begin
 for f in select p.oid from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='atelier_internal' and p.proname in ('platform_stats','review_admin_action','review_contacts','review_withdraw','conduct_admin_details','conduct_admin_action','test_notification') loop
 definition:=pg_get_functiondef(f.oid);
 if position(E'begin\n' in definition)=0 then raise exception 'Unexpected RPC body';end if;
 execute replace(definition,E'begin\n',E'begin\n if not atelier_internal.mfa_ok() then raise exception ''Vérification à deux facteurs requise'';end if;\n');
 end loop;
end$$;