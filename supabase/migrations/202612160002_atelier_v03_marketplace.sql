-- Atelier v0.3 — marketplace, role separation, booking and private media.
create schema if not exists atelier_internal;
revoke all on schema atelier_internal from public;
grant usage on schema atelier_internal to authenticated;
create table public.atelier_accounts (
 user_id uuid primary key references auth.users(id) on delete cascade,
 role text not null check(role in ('particulier','artisan')),
 created_at timestamptz not null default now()
);
create table public.atelier_admins (
 user_id uuid primary key references auth.users(id) on delete cascade,
 created_at timestamptz not null default now()
);
alter table public.atelier_accounts enable row level security;
alter table public.atelier_admins enable row level security;
revoke all on public.atelier_accounts,public.atelier_admins from anon,authenticated;
grant select on public.atelier_accounts,public.atelier_admins to authenticated;
grant insert(user_id,role) on public.atelier_accounts to authenticated;
create policy account_create on public.atelier_accounts for insert to authenticated with check(user_id=(select auth.uid()));
create policy admin_self on public.atelier_admins for select to authenticated using(user_id=(select auth.uid()));
create policy account_read on public.atelier_accounts for select to authenticated using(user_id=(select auth.uid()) or exists(select 1 from public.atelier_admins where user_id=(select auth.uid())));
create table public.atelier_professionals (
 user_id uuid primary key references public.atelier_accounts(user_id) on delete cascade,
 business_name text not null check(length(business_name) between 2 and 120),
 trade text not null check(length(trade) between 2 and 80),
 city text not null check(length(city) between 2 and 100),
 postal_code text not null check(postal_code ~ '^[0-9]{5}$'),
 siret text not null check(siret ~ '^[0-9]{14}$'),
 description text not null default '' check(length(description)<=1500),
 phone text not null default '' check(length(phone)<=30),
 lat numeric(6,2) not null check(lat between -90 and 90),
 lng numeric(6,2) not null check(lng between -180 and 180),
 published boolean not null default false,
 suspended boolean not null default false,
 verified boolean not null default false,
 plan text not null default 'Classique' check(plan in ('Classique','Essentiel','Premium')),
 created_at timestamptz not null default now()
);
alter table public.atelier_professionals enable row level security;
revoke all on public.atelier_professionals from anon,authenticated;
grant select on public.atelier_professionals to anon,authenticated;
grant insert(user_id,business_name,trade,city,postal_code,siret,description,phone,lat,lng,published) on public.atelier_professionals to authenticated;
grant update(business_name,trade,city,postal_code,siret,description,phone,lat,lng,published,suspended,verified,plan) on public.atelier_professionals to authenticated;
create policy professional_public on public.atelier_professionals for select to anon,authenticated using(published and not suspended and verified);
create policy professional_self_admin on public.atelier_professionals for select to authenticated using(user_id=(select auth.uid()) or exists(select 1 from public.atelier_admins where user_id=(select auth.uid())));
create policy professional_create on public.atelier_professionals for insert to authenticated with check(user_id=(select auth.uid()) and exists(select 1 from public.atelier_accounts a where a.user_id=(select auth.uid()) and a.role='artisan'));
create policy professional_update on public.atelier_professionals for update to authenticated using(user_id=(select auth.uid()) or exists(select 1 from public.atelier_admins where user_id=(select auth.uid()))) with check(user_id=(select auth.uid()) or exists(select 1 from public.atelier_admins where user_id=(select auth.uid())));
create function atelier_internal.protect_professional() returns trigger language plpgsql security invoker set search_path='' as $$
begin
 if current_user in ('authenticated','anon') and not exists(select 1 from public.atelier_admins where user_id=(select auth.uid())) then
  if new.plan is distinct from old.plan or new.suspended is distinct from old.suspended or new.verified is distinct from old.verified then raise exception 'Modification réservée à l administration'; end if;
  if new.siret is distinct from old.siret or new.business_name is distinct from old.business_name then
    if old.verified then raise exception 'Identité vérifiée : contacter l administration pour la modifier'; end if;
  end if;
 end if;
 return new;
end $$;
revoke all on function atelier_internal.protect_professional() from public,anon,authenticated;
create trigger protect_professional before update on public.atelier_professionals for each row execute function atelier_internal.protect_professional();
create table public.atelier_slots (
 id uuid primary key default gen_random_uuid(),
 artisan_id uuid not null references public.atelier_professionals(user_id) on delete cascade,
 starts_at timestamptz not null check(extract(minute from starts_at at time zone 'UTC')=0 and extract(second from starts_at at time zone 'UTC')=0),
 booked boolean not null default false,
 unique(artisan_id,starts_at)
);
alter table public.atelier_slots enable row level security;
revoke all on public.atelier_slots from anon,authenticated;
grant select on public.atelier_slots to anon,authenticated;
grant insert(artisan_id,starts_at),delete on public.atelier_slots to authenticated;
create policy slots_public on public.atelier_slots for select to anon,authenticated using(starts_at>now() and exists(select 1 from public.atelier_professionals p where p.user_id=artisan_id and p.published and not p.suspended and p.verified));
create policy slots_own on public.atelier_slots for select to authenticated using(artisan_id=(select auth.uid()));
create policy slots_create on public.atelier_slots for insert to authenticated with check(artisan_id=(select auth.uid()) and starts_at>now() and not booked);
create policy slots_delete on public.atelier_slots for delete to authenticated using(artisan_id=(select auth.uid()) and not booked);
create table public.atelier_bookings (
 id uuid primary key default gen_random_uuid(),
 slot_id uuid not null unique references public.atelier_slots(id) on delete restrict,
 artisan_id uuid not null references public.atelier_professionals(user_id),
 customer_id uuid not null references public.atelier_accounts(user_id),
 starts_at timestamptz not null,
 customer_name text not null check(length(customer_name) between 2 and 120),
 reason text not null check(length(reason) between 2 and 1000),
 created_at timestamptz not null default now()
);
alter table public.atelier_bookings enable row level security;
revoke all on public.atelier_bookings from anon,authenticated;
grant select on public.atelier_bookings to authenticated;
grant insert(slot_id,customer_id,customer_name,reason,artisan_id,starts_at) on public.atelier_bookings to authenticated;
create policy bookings_read on public.atelier_bookings for select to authenticated using(customer_id=(select auth.uid()) or artisan_id=(select auth.uid()));
create policy bookings_create on public.atelier_bookings for insert to authenticated with check(customer_id=(select auth.uid()) and exists(select 1 from public.atelier_accounts a where a.user_id=(select auth.uid()) and a.role='particulier'));
create function atelier_internal.claim_slot() returns trigger language plpgsql security definer set search_path='' as $$
declare v_artisan uuid; v_start timestamptz;
begin
 if auth.uid() is null or new.customer_id is distinct from auth.uid() or not exists(select 1 from public.atelier_accounts a where a.user_id=auth.uid() and a.role='particulier') then raise exception 'Compte particulier requis'; end if;
 update public.atelier_slots s set booked=true where s.id=new.slot_id and not s.booked and s.starts_at>now() and exists(select 1 from public.atelier_professionals p where p.user_id=s.artisan_id and p.published and p.verified and not p.suspended) returning s.artisan_id,s.starts_at into v_artisan,v_start;
 if not found then raise exception 'Créneau indisponible'; end if;
 new.artisan_id:=v_artisan; new.starts_at:=v_start; return new;
end $$;
revoke all on function atelier_internal.claim_slot() from public,anon,authenticated;
create trigger claim_slot before insert on public.atelier_bookings for each row execute function atelier_internal.claim_slot();
create table public.atelier_quote_requests (
 id uuid primary key default gen_random_uuid(),
 artisan_id uuid not null references public.atelier_professionals(user_id),
 customer_id uuid not null references public.atelier_accounts(user_id),
 customer_name text not null check(length(customer_name) between 2 and 120),
 description text not null check(length(description) between 5 and 3000),
 status text not null default 'Nouvelle' check(status in ('Nouvelle','En cours','Acceptée','Refusée')),
 created_at timestamptz not null default now()
);
alter table public.atelier_quote_requests enable row level security;
revoke all on public.atelier_quote_requests from anon,authenticated;
grant select on public.atelier_quote_requests to authenticated;
grant insert(id,artisan_id,customer_id,customer_name,description) on public.atelier_quote_requests to authenticated;
grant update(status) on public.atelier_quote_requests to authenticated;
create policy quotes_read on public.atelier_quote_requests for select to authenticated using(customer_id=(select auth.uid()) or artisan_id=(select auth.uid()));
create policy quotes_create on public.atelier_quote_requests for insert to authenticated with check(customer_id=(select auth.uid()) and exists(select 1 from public.atelier_accounts a where a.user_id=(select auth.uid()) and a.role='particulier') and exists(select 1 from public.atelier_professionals p where p.user_id=artisan_id and p.published and p.verified and not p.suspended and p.plan in ('Essentiel','Premium')));
create policy quotes_update on public.atelier_quote_requests for update to authenticated using(artisan_id=(select auth.uid())) with check(artisan_id=(select auth.uid()));
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('atelier-project-media','atelier-project-media',false,52428800,array['image/jpeg','image/png','image/webp','image/heic','image/heif','video/mp4','video/quicktime','video/webm']);
create policy media_read on storage.objects for select to authenticated using(bucket_id='atelier-project-media' and exists(select 1 from public.atelier_quote_requests q where q.id::text=(storage.foldername(name))[2] and q.customer_id::text=(storage.foldername(name))[1] and (q.customer_id=(select auth.uid()) or q.artisan_id=(select auth.uid()))));
create policy media_upload on storage.objects for insert to authenticated with check(bucket_id='atelier-project-media' and (storage.foldername(name))[1]=(select auth.uid())::text and exists(select 1 from public.atelier_quote_requests q where q.id::text=(storage.foldername(name))[2] and q.customer_id=(select auth.uid()) and q.status='Nouvelle'));
create function atelier_internal.platform_stats() returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or not exists(select 1 from public.atelier_admins where user_id=auth.uid()) then raise exception 'Accès administration requis'; end if;
 return jsonb_build_object('accounts',(select count(*) from public.atelier_accounts),'customers',(select count(*) from public.atelier_accounts where role='particulier'),'artisans',(select count(*) from public.atelier_accounts where role='artisan'),'profiles',(select count(*) from public.atelier_professionals),'pending',(select count(*) from public.atelier_professionals where not verified),'bookings',(select count(*) from public.atelier_bookings),'quotes',(select count(*) from public.atelier_quote_requests));
end $$;
revoke all on function atelier_internal.platform_stats() from public,anon,authenticated;
grant execute on function atelier_internal.platform_stats() to authenticated;
create function public.atelier_platform_stats() returns jsonb language sql security invoker set search_path='' as $$select atelier_internal.platform_stats()$$;
revoke all on function public.atelier_platform_stats() from public,anon,authenticated;
grant execute on function public.atelier_platform_stats() to authenticated;
alter publication supabase_realtime add table public.atelier_slots, public.atelier_bookings, public.atelier_quote_requests;
create index atelier_bookings_customer_idx on public.atelier_bookings(customer_id);
create index atelier_bookings_artisan_idx on public.atelier_bookings(artisan_id);
create index atelier_quotes_customer_idx on public.atelier_quote_requests(customer_id);
create index atelier_quotes_artisan_idx on public.atelier_quote_requests(artisan_id);
