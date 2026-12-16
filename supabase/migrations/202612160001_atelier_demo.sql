-- Initial schema, already applied to the Atelier Supabase project.
create table public.atelier_demo_artisans (
 id integer primary key, name text not null, trade text not null, city text not null,
 lat double precision not null, lng double precision not null,
 plan text not null check (plan in ('Classique','Essentiel','Premium')), rating numeric(2,1) check(rating between 1 and 5), icon text not null,
 is_demo boolean not null default true check(is_demo)
);
alter table public.atelier_demo_artisans enable row level security;
revoke all on public.atelier_demo_artisans from anon, authenticated;
grant select on public.atelier_demo_artisans to anon, authenticated;
create policy "Read fictional directory" on public.atelier_demo_artisans for select to anon,authenticated using (is_demo);
insert into public.atelier_demo_artisans (id,name,trade,city,lat,lng,plan,rating,icon) values
(1,'Élec & Habitat','Électricien','Reims',49.258,4.031,'Premium',4.9,'⚡'),
(2,'Maison & Eau','Plombier','Tinqueux',49.250,3.991,'Essentiel',null,'💧'),
(3,'Bâti Champagne','Maçon','Reims',49.268,4.052,'Classique',null,'🧱'),
(4,'Les Menuisiers du Parc','Menuisier','Bezannes',49.222,3.989,'Premium',4.8,'🪚'),
(5,'Couleurs de Reims','Peintre','Reims',49.249,4.043,'Essentiel',null,'🎨');
create table public.atelier_private_workspace(
 user_id uuid primary key references auth.users(id) on delete cascade,
 data jsonb not null default '{}'::jsonb check(jsonb_typeof(data)='object'),
 updated_at timestamptz not null default now()
);
alter table public.atelier_private_workspace enable row level security;
revoke all on public.atelier_private_workspace from anon,authenticated;
grant select,insert,update,delete on public.atelier_private_workspace to authenticated;
create policy "Own workspace select" on public.atelier_private_workspace for select to authenticated using ((select auth.uid())=user_id);
create policy "Own workspace insert" on public.atelier_private_workspace for insert to authenticated with check ((select auth.uid())=user_id);
create policy "Own workspace update" on public.atelier_private_workspace for update to authenticated using ((select auth.uid())=user_id) with check ((select auth.uid())=user_id);
create policy "Own workspace delete" on public.atelier_private_workspace for delete to authenticated using ((select auth.uid())=user_id);
