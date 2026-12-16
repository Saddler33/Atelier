-- Atelier 0.4: shared job history derived from existing bookings and quote requests.
alter table public.atelier_bookings add column artisan_name_snapshot text not null default '';
alter table public.atelier_quote_requests add column artisan_name_snapshot text not null default '', add column updated_at timestamptz not null default now();
update public.atelier_bookings b set artisan_name_snapshot=p.business_name from public.atelier_professionals p where p.user_id=b.artisan_id;
update public.atelier_quote_requests q set artisan_name_snapshot=p.business_name,updated_at=q.created_at from public.atelier_professionals p where p.user_id=q.artisan_id;
create function atelier_internal.history_snapshot() returns trigger language plpgsql security invoker set search_path='' as $$
begin
 select p.business_name into new.artisan_name_snapshot from public.atelier_professionals p where p.user_id=new.artisan_id;
 if new.artisan_name_snapshot is null then raise exception 'Professionnel indisponible'; end if;
 return new;
end $$;
revoke all on function atelier_internal.history_snapshot() from public,anon,authenticated;
create trigger zz_history_snapshot_booking before insert on public.atelier_bookings for each row execute function atelier_internal.history_snapshot();
create trigger history_snapshot_quote before insert on public.atelier_quote_requests for each row execute function atelier_internal.history_snapshot();
create function atelier_internal.quote_touch() returns trigger language plpgsql security invoker set search_path='' as $$
begin
 if new.status is distinct from old.status then new.updated_at:=now(); end if;
 return new;
end $$;
revoke all on function atelier_internal.quote_touch() from public,anon,authenticated;
create trigger quote_touch before update on public.atelier_quote_requests for each row execute function atelier_internal.quote_touch();
create table public.atelier_jobs (
 id uuid primary key default gen_random_uuid(),
 artisan_id uuid not null references public.atelier_professionals(user_id),
 customer_id uuid not null references public.atelier_accounts(user_id),
 quote_id uuid unique references public.atelier_quote_requests(id) on delete restrict,
 booking_id uuid unique references public.atelier_bookings(id) on delete restrict,
 title text not null check(length(title) between 2 and 180),
 artisan_name text not null,
 customer_name text not null,
 status text not null default 'À planifier' check(status in ('À planifier','Planifié','En cours','Terminé','Annulé')),
 planned_at timestamptz,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 closed_at timestamptz,
 check(num_nonnulls(quote_id,booking_id)=1)
);
alter table public.atelier_jobs enable row level security;
revoke all on public.atelier_jobs from anon,authenticated;
grant select on public.atelier_jobs to authenticated;
grant insert(quote_id,booking_id,title,planned_at) on public.atelier_jobs to authenticated;
grant update(title,status,planned_at) on public.atelier_jobs to authenticated;
create policy job_read on public.atelier_jobs for select to authenticated using(artisan_id=(select auth.uid()) or customer_id=(select auth.uid()));
create policy job_create on public.atelier_jobs for insert to authenticated with check(artisan_id=(select auth.uid()) and exists(select 1 from public.atelier_accounts a where a.user_id=(select auth.uid()) and a.role='artisan'));
create policy job_update on public.atelier_jobs for update to authenticated using(artisan_id=(select auth.uid())) with check(artisan_id=(select auth.uid()));
create function atelier_internal.job_from_source() returns trigger language plpgsql security invoker set search_path='' as $$
declare src record;
begin
 if auth.uid() is null or num_nonnulls(new.quote_id,new.booking_id)<>1 then raise exception 'Une demande ou un rendez-vous est requis'; end if;
 if new.quote_id is not null then
  select q.artisan_id,q.customer_id,q.artisan_name_snapshot,q.customer_name into src from public.atelier_quote_requests q where q.id=new.quote_id and q.artisan_id=auth.uid() and q.status='Acceptée';
 else
  select b.artisan_id,b.customer_id,b.artisan_name_snapshot,b.customer_name into src from public.atelier_bookings b where b.id=new.booking_id and b.artisan_id=auth.uid();
 end if;
 if not found then raise exception 'Source non autorisée ou demande non acceptée'; end if;
 new.artisan_id:=src.artisan_id; new.customer_id:=src.customer_id; new.artisan_name:=src.artisan_name_snapshot; new.customer_name:=src.customer_name;
 if new.planned_at is not null then new.status:='Planifié'; end if;
 return new;
end $$;
revoke all on function atelier_internal.job_from_source() from public,anon,authenticated;
create trigger job_from_source before insert on public.atelier_jobs for each row execute function atelier_internal.job_from_source();
create function atelier_internal.job_touch() returns trigger language plpgsql security invoker set search_path='' as $$
begin
 if new.status='Planifié' and new.planned_at is null then raise exception 'Une date de chantier est requise'; end if;
 new.updated_at:=now();
 if new.status in ('Terminé','Annulé') then
  if old.status is distinct from new.status or old.closed_at is null then new.closed_at:=now(); end if;
 else new.closed_at:=null; end if;
 return new;
end $$;
revoke all on function atelier_internal.job_touch() from public,anon,authenticated;
create trigger job_touch before update on public.atelier_jobs for each row execute function atelier_internal.job_touch();
create index atelier_jobs_customer_idx on public.atelier_jobs(customer_id,updated_at desc);
create index atelier_jobs_artisan_idx on public.atelier_jobs(artisan_id,updated_at desc);
alter publication supabase_realtime add table public.atelier_jobs;
