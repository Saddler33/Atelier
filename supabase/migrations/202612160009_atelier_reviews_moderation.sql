-- Independent of subscription: authentic experience reviews, common 48h review window.
create table public.atelier_reviews (
 id uuid primary key default gen_random_uuid(),
 artisan_id uuid not null references public.atelier_professionals(user_id),
 author_id uuid not null references public.atelier_accounts(user_id),
 rating smallint not null check(rating between 1 and 5),
 comment text not null check(length(btrim(comment)) between 5 and 2000),
 experience_date date not null check(experience_date<=current_date),
 created_at timestamptz not null default now(),
 publish_after timestamptz not null default (now()+interval '48 hours'),
 status text not null default 'pending' check(status in ('pending','published','rejected','withdrawn')),
 reviewed_at timestamptz,
 published_at timestamptz,
 refusal_reason text,
 check(artisan_id<>author_id),
 unique(artisan_id,author_id)
);
create index atelier_reviews_queue_idx on public.atelier_reviews(status,rating,created_at);
create index atelier_reviews_author_idx on public.atelier_reviews(author_id);
alter table public.atelier_reviews enable row level security;
revoke all on public.atelier_reviews from public,anon,authenticated;
grant select on public.atelier_reviews to authenticated;
grant insert(artisan_id,author_id,rating,comment,experience_date) on public.atelier_reviews to authenticated;
create policy reviews_private_read on public.atelier_reviews for select to authenticated using(author_id=(select auth.uid()) or exists(select 1 from public.atelier_admins where user_id=(select auth.uid())));
create policy reviews_create on public.atelier_reviews for insert to authenticated with check(
 author_id=(select auth.uid()) and status='pending' and exists(select 1 from public.atelier_accounts a where a.user_id=(select auth.uid()) and a.role='particulier')
 and exists(select 1 from public.atelier_professionals p where p.user_id=artisan_id and p.published and p.verified and not p.suspended)
);
create table public.atelier_public_reviews (
 id uuid primary key references public.atelier_reviews(id) on delete cascade,
 artisan_id uuid not null references public.atelier_professionals(user_id),
 rating smallint not null check(rating between 1 and 5),
 comment text not null,
 experience_date date not null,
 created_at timestamptz not null,
 published_at timestamptz not null
);
create index atelier_public_reviews_artisan_idx on public.atelier_public_reviews(artisan_id,published_at desc);
alter table public.atelier_public_reviews enable row level security;
revoke all on public.atelier_public_reviews from public,anon,authenticated;
grant select on public.atelier_public_reviews to anon,authenticated;
create policy reviews_public_read on public.atelier_public_reviews for select to anon,authenticated using(
 published_at>now()-interval '3 years' and exists(select 1 from public.atelier_professionals p where p.user_id=artisan_id and p.published and p.verified and not p.suspended)
);
create view public.atelier_review_summary with (security_invoker=true) as select artisan_id,count(*) as review_count,round(avg(rating),1) as average_rating from public.atelier_public_reviews group by artisan_id;
revoke all on public.atelier_review_summary from public,anon,authenticated;
grant select on public.atelier_review_summary to anon,authenticated;
create table public.atelier_review_reports (
 id uuid primary key default gen_random_uuid(),
 review_id uuid not null references public.atelier_reviews(id) on delete cascade,
 reporter_id uuid not null references auth.users(id) on delete cascade,
 reason text not null check(length(btrim(reason)) between 5 and 1000),
 created_at timestamptz not null default now(),
 resolved_at timestamptz,
 unique(review_id,reporter_id)
);
alter table public.atelier_review_reports enable row level security;
revoke all on public.atelier_review_reports from public,anon,authenticated;
grant select on public.atelier_review_reports to authenticated;
grant insert(review_id,reporter_id,reason) on public.atelier_review_reports to authenticated;
create policy review_reports_read on public.atelier_review_reports for select to authenticated using(reporter_id=(select auth.uid()) or exists(select 1 from public.atelier_admins where user_id=(select auth.uid())));
create policy review_reports_insert on public.atelier_review_reports for insert to authenticated with check(reporter_id=(select auth.uid()) and exists(select 1 from public.atelier_public_reviews r where r.id=review_id));
create table public.atelier_review_moderation (
 id uuid primary key default gen_random_uuid(),
 review_id uuid not null references public.atelier_reviews(id) on delete cascade,
 admin_id uuid not null references public.atelier_admins(user_id),
 action text not null,
 note text not null check(length(note)<=2000),
 created_at timestamptz not null default now()
);
alter table public.atelier_review_moderation enable row level security;
revoke all on public.atelier_review_moderation from public,anon,authenticated;
grant select on public.atelier_review_moderation to authenticated;
create policy review_audit_admin on public.atelier_review_moderation for select to authenticated using(exists(select 1 from public.atelier_admins where user_id=(select auth.uid())));
create function atelier_internal.review_notify_sync() returns trigger language plpgsql security definer set search_path='' as $$
declare a record;
begin
 if TG_TABLE_NAME='atelier_review_reports' then
 for a in select user_id from public.atelier_admins loop
 perform atelier_internal.emit_notification(a.user_id,'review_moderation','Avis signalé','Un avis fait l’objet d’un signalement. Consultez la modération.');
 end loop;return new;
 end if;
 if TG_OP='INSERT' then
 if new.rating<3 then
 for a in select user_id from public.atelier_admins loop
 perform atelier_internal.emit_notification(a.user_id,'review_moderation','Avis prioritaire à examiner','Un avis de 1 ou 2 clés a été déposé. Consultez la modération sous 48 h.');
 end loop;
 end if;
 return new;
 end if;
 if new.status is distinct from old.status then
 if new.status='published' then
 insert into public.atelier_public_reviews(id,artisan_id,rating,comment,experience_date,created_at,published_at)
 values(new.id,new.artisan_id,new.rating,new.comment,new.experience_date,new.created_at,new.published_at);
 perform atelier_internal.emit_notification(new.artisan_id,'review','Nouvel avis publié','Un particulier a publié un avis sur votre profil.');
 perform atelier_internal.emit_notification(new.author_id,'review','Votre avis est publié','Votre avis est désormais visible sur le profil professionnel.');
 else
 delete from public.atelier_public_reviews where id=new.id;
 if new.status='rejected' then perform atelier_internal.emit_notification(new.author_id,'review','Décision concernant votre avis','Consultez Mes avis pour connaître le motif de refus.');end if;
 end if;
 end if;return new;
end $$;
revoke all on function atelier_internal.review_notify_sync() from public,anon,authenticated;
create trigger review_sync after insert or update on public.atelier_reviews for each row execute function atelier_internal.review_notify_sync();
create trigger review_report_alert after insert on public.atelier_review_reports for each row execute function atelier_internal.review_notify_sync();
create function atelier_internal.review_publish_due() returns void language sql security definer set search_path='' as $$
 update public.atelier_reviews set status='published',published_at=now() where id in (select id from public.atelier_reviews where status='pending' and publish_after<=now() order by publish_after limit 200 for update skip locked)
$$;
revoke all on function atelier_internal.review_publish_due() from public,anon,authenticated;
select cron.schedule('atelier-review-publication','* * * * *','select atelier_internal.review_publish_due();');
create function atelier_internal.review_admin_action(p_id uuid,p_action text,p_reason text,p_note text) returns void language plpgsql security definer set search_path='' as $$
declare r public.atelier_reviews%rowtype;
begin
 if auth.uid() is null or not exists(select 1 from public.atelier_admins where user_id=auth.uid()) then raise exception 'Accès administration requis';end if;
 select * into r from public.atelier_reviews where id=p_id for update;
 if not found then raise exception 'Avis indisponible';end if;
 if p_action not in ('reviewed','note','reject','resolve_reports') or length(coalesce(p_note,''))>2000 then raise exception 'Action invalide';end if;
 if p_action='reject' then
 if r.status not in ('pending','published') or p_reason not in ('Expérience non authentique','Contenu illicite ou insultant','Données personnelles','Publicité ou hors sujet','Conflit d’intérêts') or length(btrim(coalesce(p_note,'')))<15 then raise exception 'Motif objectif et explication nécessaires';end if;
 update public.atelier_reviews set status='rejected',reviewed_at=now(),refusal_reason=p_reason||' : '||p_note where id=p_id;
 elsif p_action='reviewed' then update public.atelier_reviews set reviewed_at=now() where id=p_id;
 elsif p_action='resolve_reports' then update public.atelier_review_reports set resolved_at=now() where review_id=p_id and resolved_at is null;
 end if;
 insert into public.atelier_review_moderation(review_id,admin_id,action,note) values(p_id,auth.uid(),p_action,case when p_action='reject' then p_reason||' : '||p_note else coalesce(p_note,'') end);
end $$;
revoke all on function atelier_internal.review_admin_action(uuid,text,text,text) from public,anon,authenticated;
grant execute on function atelier_internal.review_admin_action(uuid,text,text,text) to authenticated;
create function public.atelier_review_admin_action(p_id uuid,p_action text,p_reason text,p_note text) returns void language sql security invoker set search_path='' as $$select atelier_internal.review_admin_action(p_id,p_action,p_reason,p_note)$$;
revoke all on function public.atelier_review_admin_action(uuid,text,text,text) from public,anon,authenticated;
grant execute on function public.atelier_review_admin_action(uuid,text,text,text) to authenticated;
create function atelier_internal.review_contacts(p_id uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
 if auth.uid() is null or not exists(select 1 from public.atelier_admins where user_id=auth.uid()) then raise exception 'Accès administration requis';end if;
 select jsonb_build_object('client_email',u.email,'artisan_email',v.email,'artisan_name',p.business_name,'artisan_phone',p.phone) into result from public.atelier_reviews r join auth.users u on u.id=r.author_id join auth.users v on v.id=r.artisan_id join public.atelier_professionals p on p.user_id=r.artisan_id where r.id=p_id;
 return result;
end $$;
revoke all on function atelier_internal.review_contacts(uuid) from public,anon,authenticated;
grant execute on function atelier_internal.review_contacts(uuid) to authenticated;
create function public.atelier_review_contacts(p_id uuid) returns jsonb language sql security invoker set search_path='' as $$select atelier_internal.review_contacts(p_id)$$;
revoke all on function public.atelier_review_contacts(uuid) from public,anon,authenticated;
grant execute on function public.atelier_review_contacts(uuid) to authenticated;
create function atelier_internal.review_withdraw(p_id uuid) returns void language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null then raise exception 'Connexion requise';end if;
 update public.atelier_reviews set status='withdrawn' where id=p_id and author_id=auth.uid() and status in ('pending','published');
 if not found then raise exception 'Avis indisponible';end if;
end $$;
revoke all on function atelier_internal.review_withdraw(uuid) from public,anon,authenticated;
grant execute on function atelier_internal.review_withdraw(uuid) to authenticated;
create function public.atelier_review_withdraw(p_id uuid) returns void language sql security invoker set search_path='' as $$select atelier_internal.review_withdraw(p_id)$$;
revoke all on function public.atelier_review_withdraw(uuid) from public,anon,authenticated;
grant execute on function public.atelier_review_withdraw(uuid) to authenticated;