-- Confidential conduct reports; independent of public reviews and subscriptions.
create table public.atelier_conduct_reports (
 id uuid primary key default gen_random_uuid(),
 reporter_id uuid not null references public.atelier_accounts(user_id),
 target_id uuid not null references public.atelier_accounts(user_id),
 target_label text not null,
 job_id uuid references public.atelier_jobs(id) on delete restrict,
 category text not null check(category in ('respect','harassment','discrimination','safety','fraud','payment','commitments','work_quality','property','privacy','misuse','other')),
 description text not null check(length(btrim(description)) between 20 and 4000),
 status text not null default 'received' check(status in ('received','examining','contacted','resolved','closed')),
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 check(reporter_id<>target_id)
);
create index conduct_reporter_idx on public.atelier_conduct_reports(reporter_id,created_at desc);
create index conduct_status_idx on public.atelier_conduct_reports(status,created_at desc);
alter table public.atelier_conduct_reports enable row level security;
revoke all on public.atelier_conduct_reports from public,anon,authenticated;
grant select on public.atelier_conduct_reports to authenticated;
grant insert(reporter_id,target_id,job_id,category,description) on public.atelier_conduct_reports to authenticated;
create policy conduct_read on public.atelier_conduct_reports for select to authenticated using(reporter_id=(select auth.uid()) or exists(select 1 from public.atelier_admins where user_id=(select auth.uid())));
create policy conduct_insert on public.atelier_conduct_reports for insert to authenticated with check(reporter_id=(select auth.uid()) and status='received');
create function atelier_internal.conduct_validate() returns trigger language plpgsql security definer set search_path='' as $$
declare own_role text; other_role text; a uuid; c uuid; related boolean; label text;
begin
 if auth.uid() is null or new.reporter_id<>auth.uid() or new.reporter_id=new.target_id then raise exception 'Signalement non autorisé';end if;
 select role into own_role from public.atelier_accounts where user_id=new.reporter_id;
 select role into other_role from public.atelier_accounts where user_id=new.target_id;
 if own_role not in ('artisan','particulier') or other_role not in ('artisan','particulier') or own_role=other_role or own_role is null or other_role is null then raise exception 'Profil non autorisé';end if;
 a:=case when own_role='artisan' then new.reporter_id else new.target_id end;
 c:=case when own_role='particulier' then new.reporter_id else new.target_id end;
 select exists(select 1 from public.atelier_jobs where artisan_id=a and customer_id=c) or exists(select 1 from public.atelier_bookings where artisan_id=a and customer_id=c) or exists(select 1 from public.atelier_quote_requests where artisan_id=a and customer_id=c) into related;
 if not related and (own_role='artisan' or not exists(select 1 from public.atelier_professionals where user_id=a and published and verified and not suspended)) then raise exception 'Profil non accessible';end if;
 if new.job_id is not null and not exists(select 1 from public.atelier_jobs where id=new.job_id and artisan_id=a and customer_id=c) then raise exception 'Chantier non associé aux deux comptes';end if;
 if own_role='particulier' then select business_name into label from public.atelier_professionals where user_id=a;
 else select t.name into label from (select customer_name as name,created_at from public.atelier_jobs where artisan_id=a and customer_id=c union all select customer_name,created_at from public.atelier_bookings where artisan_id=a and customer_id=c union all select customer_name,created_at from public.atelier_quote_requests where artisan_id=a and customer_id=c) t order by t.created_at desc limit 1;end if;
 new.target_label:=coalesce(nullif(btrim(label),''),'Utilisateur Atelier');
 perform pg_advisory_xact_lock(hashtextextended(new.reporter_id::text,2));
 if (select count(*) from public.atelier_conduct_reports where reporter_id=new.reporter_id and created_at>now()-interval '24 hours')>=5 then raise exception 'Limite de cinq signalements par 24 heures. Contactez Atelier pour une situation supplémentaire.';end if;
 if exists(select 1 from public.atelier_conduct_reports where reporter_id=new.reporter_id and target_id=new.target_id and category=new.category and description=new.description and job_id is not distinct from new.job_id and created_at>now()-interval '24 hours') then raise exception 'Ce signalement a déjà été transmis';end if;
 return new;
end $$;
revoke all on function atelier_internal.conduct_validate() from public,anon,authenticated;
create trigger conduct_validate before insert on public.atelier_conduct_reports for each row execute function atelier_internal.conduct_validate();
create function atelier_internal.conduct_alert() returns trigger language plpgsql security definer set search_path='' as $$
declare a record;
begin
 for a in select user_id from public.atelier_admins loop
 perform atelier_internal.emit_notification(a.user_id,'conduct_admin','Nouveau signalement','Un signalement confidentiel nécessite votre attention. Consultez l’administration.');
 end loop;return new;
end $$;
revoke all on function atelier_internal.conduct_alert() from public,anon,authenticated;
create trigger conduct_alert after insert on public.atelier_conduct_reports for each row execute function atelier_internal.conduct_alert();
create table public.atelier_conduct_actions (
 id uuid primary key default gen_random_uuid(),
 report_id uuid not null references public.atelier_conduct_reports(id) on delete cascade,
 admin_id uuid not null references public.atelier_admins(user_id),
 status text not null,
 note text not null check(length(btrim(note)) between 5 and 3000),
 created_at timestamptz not null default now()
);
create index conduct_actions_report_idx on public.atelier_conduct_actions(report_id,created_at desc);
alter table public.atelier_conduct_actions enable row level security;
revoke all on public.atelier_conduct_actions from public,anon,authenticated;
grant select on public.atelier_conduct_actions to authenticated;
create policy conduct_actions_admin on public.atelier_conduct_actions for select to authenticated using(exists(select 1 from public.atelier_admins where user_id=(select auth.uid())));
create function atelier_internal.conduct_admin_action(p_id uuid,p_status text,p_note text) returns void language plpgsql security definer set search_path='' as $$
declare r public.atelier_conduct_reports%rowtype;
begin
 if auth.uid() is null or not exists(select 1 from public.atelier_admins where user_id=auth.uid()) then raise exception 'Accès administration requis';end if;
 if p_status not in ('received','examining','contacted','resolved','closed') or length(btrim(coalesce(p_note,''))) not between 5 and 3000 then raise exception 'Statut et note de suivi requis';end if;
 select * into r from public.atelier_conduct_reports where id=p_id for update;
 if not found then raise exception 'Signalement indisponible';end if;
 insert into public.atelier_conduct_actions(report_id,admin_id,status,note) values(p_id,auth.uid(),p_status,p_note);
 update public.atelier_conduct_reports set status=p_status,updated_at=now() where id=p_id;
 if r.status<>p_status then perform atelier_internal.emit_notification(r.reporter_id,'conduct_update','Suivi de votre signalement','Atelier a mis à jour votre dossier. Consultez vos signalements.');end if;
end $$;
revoke all on function atelier_internal.conduct_admin_action(uuid,text,text) from public,anon,authenticated;
grant execute on function atelier_internal.conduct_admin_action(uuid,text,text) to authenticated;
create function public.atelier_conduct_admin_action(p_id uuid,p_status text,p_note text) returns void language sql security invoker set search_path='' as $$select atelier_internal.conduct_admin_action(p_id,p_status,p_note)$$;
revoke all on function public.atelier_conduct_admin_action(uuid,text,text) from public,anon,authenticated;
grant execute on function public.atelier_conduct_admin_action(uuid,text,text) to authenticated;
create function atelier_internal.conduct_admin_details(p_id uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
 if auth.uid() is null or not exists(select 1 from public.atelier_admins where user_id=auth.uid()) then raise exception 'Accès administration requis';end if;
 select jsonb_build_object('reporter_email',u.email,'target_email',v.email,'reporter_role',a.role,'target_role',b.role,'reporter_name',coalesce(p.business_name,'Particulier'),'target_name',r.target_label,'reporter_phone',p.phone,'target_phone',q.phone,'job_title',j.title,'job_status',j.status) into result from public.atelier_conduct_reports r join auth.users u on u.id=r.reporter_id join auth.users v on v.id=r.target_id join public.atelier_accounts a on a.user_id=r.reporter_id join public.atelier_accounts b on b.user_id=r.target_id left join public.atelier_professionals p on p.user_id=r.reporter_id left join public.atelier_professionals q on q.user_id=r.target_id left join public.atelier_jobs j on j.id=r.job_id where r.id=p_id;
 return result;
end $$;
revoke all on function atelier_internal.conduct_admin_details(uuid) from public,anon,authenticated;
grant execute on function atelier_internal.conduct_admin_details(uuid) to authenticated;
create function public.atelier_conduct_admin_details(p_id uuid) returns jsonb language sql security invoker set search_path='' as $$select atelier_internal.conduct_admin_details(p_id)$$;
revoke all on function public.atelier_conduct_admin_details(uuid) from public,anon,authenticated;
grant execute on function public.atelier_conduct_admin_details(uuid) to authenticated;