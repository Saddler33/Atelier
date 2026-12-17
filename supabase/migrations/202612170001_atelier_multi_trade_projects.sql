-- v0.16 private multi-trade project workspace.
create table public.atelier_projects (
 id uuid primary key default gen_random_uuid(), customer_id uuid not null references public.atelier_accounts(user_id),
 title text not null check(length(btrim(title)) between 2 and 120),
 kind text not null check(kind in ('Rénovation complète','Salle de bain','Cuisine','Construction','Extension','Extérieur','Autre')),
 city text not null check(length(btrim(city)) between 2 and 100), postal_code text not null check(postal_code ~ '^[0-9]{5}$'),
 description text not null default '' check(length(description)<=3000),
 area_m2 numeric(10,2) check(area_m2>0), budget_ttc numeric(14,2) check(budget_ttc>=0),
 desired_start date, created_at timestamptz not null default now(), archived boolean not null default false
);
create index atelier_projects_customer_idx on public.atelier_projects(customer_id,created_at desc);
create table public.atelier_project_lots (
 id uuid primary key default gen_random_uuid(), project_id uuid not null references public.atelier_projects(id) on delete restrict,
 trade text not null check(length(btrim(trade)) between 2 and 80), description text not null default '' check(length(description)<=2000),
 committed_ttc numeric(14,2) check(committed_ttc>=0), paid_ttc numeric(14,2) check(paid_ttc>=0),
 start_date date, end_date date, progress smallint not null default 0 check(progress between 0 and 100),
 predecessor_id uuid references public.atelier_project_lots(id) on delete restrict,
 created_at timestamptz not null default now(), unique(project_id,trade),
 check(end_date is null or start_date is null or end_date>=start_date), check(predecessor_id is null or predecessor_id<>id)
);
create table public.atelier_project_links (
 id uuid primary key default gen_random_uuid(), lot_id uuid not null references public.atelier_project_lots(id) on delete restrict,
 quote_id uuid unique references public.atelier_quote_requests(id) on delete restrict,
 job_id uuid unique references public.atelier_jobs(id) on delete restrict,
 created_at timestamptz not null default now(), check(num_nonnulls(quote_id,job_id)=1)
);
create index atelier_project_links_lot_idx on public.atelier_project_links(lot_id);
alter table public.atelier_projects enable row level security;
alter table public.atelier_project_lots enable row level security;
alter table public.atelier_project_links enable row level security;
revoke all on public.atelier_projects,public.atelier_project_lots,public.atelier_project_links from public,anon,authenticated;
grant select on public.atelier_projects,public.atelier_project_lots,public.atelier_project_links to authenticated;
grant insert(customer_id,title,kind,city,postal_code,description,area_m2,budget_ttc,desired_start),update(title,kind,city,postal_code,description,area_m2,budget_ttc,desired_start,archived) on public.atelier_projects to authenticated;
grant insert(project_id,trade,description,committed_ttc,paid_ttc,start_date,end_date,progress,predecessor_id),update(description,committed_ttc,paid_ttc,start_date,end_date,progress,predecessor_id) on public.atelier_project_lots to authenticated;
grant insert(lot_id,quote_id,job_id),delete on public.atelier_project_links to authenticated;
create policy projects_owner on public.atelier_projects for all to authenticated using(customer_id=(select auth.uid())) with check(customer_id=(select auth.uid()) and exists(select 1 from public.atelier_accounts where user_id=(select auth.uid()) and role='particulier'));
create policy lots_owner on public.atelier_project_lots for all to authenticated using(exists(select 1 from public.atelier_projects p where p.id=project_id and p.customer_id=(select auth.uid()))) with check(exists(select 1 from public.atelier_projects p where p.id=project_id and p.customer_id=(select auth.uid())));
create policy links_owner on public.atelier_project_links for all to authenticated using(exists(select 1 from public.atelier_project_lots l join public.atelier_projects p on p.id=l.project_id where l.id=lot_id and p.customer_id=(select auth.uid()))) with check(exists(select 1 from public.atelier_project_lots l join public.atelier_projects p on p.id=l.project_id where l.id=lot_id and p.customer_id=(select auth.uid())));
create function atelier_internal.project_dependency_check() returns trigger language plpgsql security invoker set search_path='' as $$
begin
 perform pg_advisory_xact_lock(hashtextextended(new.project_id::text,16));
 if new.predecessor_id is not null then
 if not exists(select 1 from public.atelier_project_lots where id=new.predecessor_id and project_id=new.project_id) then raise exception 'Le lot précédent doit appartenir au projet';end if;
 if exists(with recursive chain(id,predecessor_id) as (select id,predecessor_id from public.atelier_project_lots where id=new.predecessor_id union select l.id,l.predecessor_id from public.atelier_project_lots l join chain c on l.id=c.predecessor_id) select 1 from chain where id=new.id) then raise exception 'Dépendance circulaire interdite';end if;
 end if;return new;
end $$;
revoke all on function atelier_internal.project_dependency_check() from public,anon,authenticated;
create trigger project_dependency_check before insert or update on public.atelier_project_lots for each row execute function atelier_internal.project_dependency_check();
create function atelier_internal.project_link_check() returns trigger language plpgsql security invoker set search_path='' as $$
declare q uuid;
begin
 perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text,16));
 if new.quote_id is not null then
 if not exists(select 1 from public.atelier_quote_requests where id=new.quote_id and customer_id=auth.uid()) then raise exception 'Demande non accessible';end if;
 if exists(select 1 from public.atelier_project_links x join public.atelier_jobs j on j.id=x.job_id where j.quote_id=new.quote_id) then raise exception 'Ce chantier est déjà rattaché';end if;
 else
 select quote_id into q from public.atelier_jobs where id=new.job_id and customer_id=auth.uid();
 if not found then raise exception 'Chantier non accessible';end if;
 if q is not null and exists(select 1 from public.atelier_project_links where quote_id=q) then raise exception 'La demande d’origine est déjà rattachée';end if;
 end if;return new;
end $$;
revoke all on function atelier_internal.project_link_check() from public,anon,authenticated;
create trigger project_link_check before insert on public.atelier_project_links for each row execute function atelier_internal.project_link_check();
-- Atomic batch creation reuses existing quote RLS, triggers and notifications.
create function public.atelier_project_send(p_project uuid,p_name text,p_requests jsonb) returns jsonb language plpgsql security invoker set search_path='' as $$
declare item jsonb; l public.atelier_project_lots%rowtype; p public.atelier_projects%rowtype; pro public.atelier_professionals%rowtype; qid uuid; out_rows jsonb:='[]'::jsonb;
begin
 if auth.uid() is null or not atelier_internal.mfa_ok() then raise exception 'Connexion vérifiée requise';end if;
 select * into p from public.atelier_projects where id=p_project and customer_id=auth.uid() and not archived;
 if not found then raise exception 'Projet indisponible';end if;
 if length(btrim(coalesce(p_name,''))) not between 2 and 120 or jsonb_typeof(p_requests)<>'array' or jsonb_array_length(p_requests) not between 1 and 15 then raise exception 'Sélection invalide (1 à 15 demandes)';end if;
 perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text,16));
 for item in select value from jsonb_array_elements(p_requests) loop
 select * into l from public.atelier_project_lots where id=(item->>'lot_id')::uuid and project_id=p.id;
 if not found then raise exception 'Lot non accessible';end if;
 select * into pro from public.atelier_professionals where user_id=(item->>'artisan_id')::uuid and published and verified and not suspended and plan in ('Essentiel','Premium') and trade=l.trade;
 if not found then raise exception 'Artisan non éligible pour ce lot';end if;
 if exists(select 1 from public.atelier_project_links x join public.atelier_quote_requests q on q.id=x.quote_id where x.lot_id=l.id and q.artisan_id=pro.user_id) then raise exception 'Une demande existe déjà pour ce lot et cet artisan';end if;
 if length(btrim(coalesce(item->>'description',''))) not between 5 and 2400 then raise exception 'Description du lot requise';end if;
 qid:=gen_random_uuid();
 insert into public.atelier_quote_requests(id,artisan_id,customer_id,customer_name,description) values(qid,pro.user_id,auth.uid(),btrim(p_name),'Projet multi-artisans · Lot : '||l.trade||' · '||p.city||' '||p.postal_code||E'\n'||btrim(item->>'description'));
 insert into public.atelier_project_links(lot_id,quote_id) values(l.id,qid);
 out_rows:=out_rows||jsonb_build_array(jsonb_build_object('quote_id',qid,'lot_id',l.id,'artisan_id',pro.user_id));
 end loop;return out_rows;
end $$;
revoke all on function public.atelier_project_send(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.atelier_project_send(uuid,text,jsonb) to authenticated;
-- Private owner-only media, explicitly shared via existing quote media upload if chosen.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('atelier-renovation-media','atelier-renovation-media',false,52428800,array['image/jpeg','image/png','image/webp','image/heic','image/heif','video/mp4','video/quicktime','video/webm','application/pdf']);
create policy project_media_read on storage.objects for select to authenticated using(bucket_id='atelier-renovation-media' and (select atelier_internal.mfa_ok()) and (storage.foldername(name))[1]=auth.uid()::text and exists(select 1 from public.atelier_projects p where p.id::text=(storage.foldername(name))[2] and p.customer_id=auth.uid()));
create policy project_media_add on storage.objects for insert to authenticated with check(bucket_id='atelier-renovation-media' and (select atelier_internal.mfa_ok()) and (storage.foldername(name))[1]=auth.uid()::text and exists(select 1 from public.atelier_projects p where p.id::text=(storage.foldername(name))[2] and p.customer_id=auth.uid() and not p.archived));
create policy project_media_delete on storage.objects for delete to authenticated using(bucket_id='atelier-renovation-media' and (select atelier_internal.mfa_ok()) and (storage.foldername(name))[1]=auth.uid()::text and exists(select 1 from public.atelier_projects p where p.id::text=(storage.foldername(name))[2] and p.customer_id=auth.uid()));
-- Explicitly enabled collaboration: only room title and messages, not the private project record.
create table public.atelier_project_rooms (
 id uuid primary key default gen_random_uuid(), project_id uuid unique not null references public.atelier_projects(id), owner_id uuid not null references public.atelier_accounts(user_id), title text not null check(length(btrim(title)) between 2 and 120), enabled boolean not null default true, created_at timestamptz not null default now()
);
create table public.atelier_project_members (
 room_id uuid not null references public.atelier_project_rooms(id), artisan_id uuid not null references public.atelier_professionals(user_id),
 state text not null default 'invited' check(state in ('invited','accepted','declined','revoked')),
 created_at timestamptz not null default now(), primary key(room_id,artisan_id)
);
create table public.atelier_project_messages (
 id uuid primary key default gen_random_uuid(), room_id uuid not null references public.atelier_project_rooms(id),
 author_id uuid not null references public.atelier_accounts(user_id), author_label text not null, message text not null check(length(btrim(message)) between 1 and 2000), created_at timestamptz not null default now()
);
create index project_messages_room_idx on public.atelier_project_messages(room_id,created_at desc);
alter table public.atelier_project_rooms enable row level security;
alter table public.atelier_project_members enable row level security;
alter table public.atelier_project_messages enable row level security;
revoke all on public.atelier_project_rooms,public.atelier_project_members,public.atelier_project_messages from public,anon,authenticated;
grant select on public.atelier_project_rooms,public.atelier_project_members,public.atelier_project_messages to authenticated;
grant insert(project_id,owner_id,title),update(title,enabled) on public.atelier_project_rooms to authenticated;
grant insert(room_id,author_id,message) on public.atelier_project_messages to authenticated;
create function atelier_internal.project_room_access(rid uuid,accepted_only boolean) returns boolean language sql stable security definer set search_path='' as $$
 select atelier_internal.mfa_ok() and exists(select 1 from public.atelier_project_rooms r where r.id=rid and (r.owner_id=auth.uid() or (r.enabled and exists(select 1 from public.atelier_project_members m where m.room_id=r.id and m.artisan_id=auth.uid() and (m.state='accepted' or (not accepted_only and m.state='invited'))))))
$$;
revoke all on function atelier_internal.project_room_access(uuid,boolean) from public,anon,authenticated;
grant execute on function atelier_internal.project_room_access(uuid,boolean) to authenticated;
create policy room_read on public.atelier_project_rooms for select to authenticated using(atelier_internal.project_room_access(id,false));
create policy room_add on public.atelier_project_rooms for insert to authenticated with check(owner_id=auth.uid() and exists(select 1 from public.atelier_projects p where p.id=project_id and p.customer_id=auth.uid() and not p.archived));
create policy room_edit on public.atelier_project_rooms for update to authenticated using(owner_id=auth.uid()) with check(owner_id=auth.uid());
create policy member_read on public.atelier_project_members for select to authenticated using(atelier_internal.project_room_access(room_id,true) or artisan_id=auth.uid());
create policy message_read on public.atelier_project_messages for select to authenticated using(atelier_internal.project_room_access(room_id,true));
create policy message_add on public.atelier_project_messages for insert to authenticated with check(author_id=auth.uid() and atelier_internal.project_room_access(room_id,true) and exists(select 1 from public.atelier_project_rooms r where r.id=room_id and r.enabled));
create function atelier_internal.project_message_label() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or new.author_id<>auth.uid() or not atelier_internal.project_room_access(new.room_id,true) then raise exception 'Accès refusé';end if;
 select business_name into new.author_label from public.atelier_professionals where user_id=auth.uid();
 new.author_label:=coalesce(new.author_label,'Particulier');
 return new;
end $$;
revoke all on function atelier_internal.project_message_label() from public,anon,authenticated;
create trigger project_message_label before insert on public.atelier_project_messages for each row execute function atelier_internal.project_message_label();
create function atelier_internal.project_member_action(rid uuid,aid uuid,action text) returns void language plpgsql security definer set search_path='' as $$
declare r public.atelier_project_rooms%rowtype;
begin
 if not atelier_internal.mfa_ok() then raise exception 'Connexion requise';end if;
 select * into r from public.atelier_project_rooms where id=rid for update;
 if not found then raise exception 'Discussion indisponible';end if;
 if action='invite' and r.owner_id=auth.uid() and r.enabled then
 if not exists(select 1 from public.atelier_project_lots l join public.atelier_project_links x on x.lot_id=l.id join public.atelier_jobs j on j.id=x.job_id or j.quote_id=x.quote_id where l.project_id=r.project_id and j.customer_id=r.owner_id and j.artisan_id=aid and j.status<>'Annulé') then raise exception 'Artisan sans chantier rattaché';end if;
 insert into public.atelier_project_members(room_id,artisan_id) values(rid,aid) on conflict(room_id,artisan_id) do update set state='invited' where atelier_project_members.state in ('declined','revoked');
 if found then perform atelier_internal.emit_notification(aid,'project_room','Invitation à une discussion','Un particulier vous invite à échanger sur son projet.');end if;
 elsif action='revoke' and r.owner_id=auth.uid() then update public.atelier_project_members set state='revoked' where room_id=rid and artisan_id=aid;
 elsif action in ('accepted','declined') and aid=auth.uid() and r.enabled then update public.atelier_project_members set state=action where room_id=rid and artisan_id=aid and state in ('invited','accepted');
 else raise exception 'Action non autorisée';end if;
end $$;
revoke all on function atelier_internal.project_member_action(uuid,uuid,text) from public,anon,authenticated;
grant execute on function atelier_internal.project_member_action(uuid,uuid,text) to authenticated;
create function public.atelier_project_member_action(rid uuid,aid uuid,action text) returns void language sql security invoker set search_path='' as $$select atelier_internal.project_member_action(rid,aid,action)$$;
revoke all on function public.atelier_project_member_action(uuid,uuid,text) from public,anon,authenticated;
grant execute on function public.atelier_project_member_action(uuid,uuid,text) to authenticated;
create function atelier_internal.project_message_notice() returns trigger language plpgsql security definer set search_path='' as $$
declare a record;
begin
 for a in select owner_id as uid from public.atelier_project_rooms where id=new.room_id and enabled union select artisan_id from public.atelier_project_members where room_id=new.room_id and state='accepted' loop
 if a.uid<>new.author_id then perform atelier_internal.emit_notification(a.uid,'project_room','Nouveau message de projet','Un participant a publié un message dans la discussion.');end if;
 end loop;return new;
end $$;
revoke all on function atelier_internal.project_message_notice() from public,anon,authenticated;
create trigger project_message_notice after insert on public.atelier_project_messages for each row execute function atelier_internal.project_message_notice();
do $$declare t text;begin foreach t in array array['atelier_projects','atelier_project_lots','atelier_project_links','atelier_project_rooms','atelier_project_members','atelier_project_messages'] loop execute format('create policy atelier_mfa_guard on public.%I as restrictive for all to authenticated using ((select atelier_internal.mfa_ok())) with check ((select atelier_internal.mfa_ok()))',t);end loop;end$$;