-- Atelier 0.7: private notification inbox, device subscriptions and push delivery queue.
create extension if not exists pg_net with schema extensions;
create extension if not exists pg_cron;
create table public.atelier_notifications (
 id uuid primary key default gen_random_uuid(),
 recipient_id uuid not null references auth.users(id) on delete cascade,
 event_type text not null,
 title text not null,
 body text not null,
 created_at timestamptz not null default now(),
 read_at timestamptz
);
create index atelier_notifications_recipient_idx on public.atelier_notifications(recipient_id,created_at desc);
alter table public.atelier_notifications enable row level security;
revoke all on public.atelier_notifications from public,anon,authenticated;
grant select,update(read_at) on public.atelier_notifications to authenticated;
create policy notification_own_read on public.atelier_notifications for select to authenticated using(recipient_id=(select auth.uid()));
create policy notification_own_update on public.atelier_notifications for update to authenticated using(recipient_id=(select auth.uid())) with check(recipient_id=(select auth.uid()));
create table public.atelier_push_subscriptions (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references auth.users(id) on delete cascade,
 endpoint text not null unique check(length(endpoint) between 20 and 2048 and endpoint ~ '^https://(fcm[.]googleapis[.]com|updates[.]push[.]services[.]mozilla[.]com|web[.]push[.]apple[.]com|[a-z0-9-]+[.]notify[.]windows[.]com)/[^[:space:]]+$'),
 p256dh text not null check(p256dh ~ '^[A-Za-z0-9_-]{87}$'),
 auth_secret text not null check(auth_secret ~ '^[A-Za-z0-9_-]{22}$'),
 created_at timestamptz not null default now()
);
create index atelier_push_user_idx on public.atelier_push_subscriptions(user_id);
alter table public.atelier_push_subscriptions enable row level security;
revoke all on public.atelier_push_subscriptions from public,anon,authenticated;
grant select,delete on public.atelier_push_subscriptions to authenticated;
grant insert(user_id,endpoint,p256dh,auth_secret) on public.atelier_push_subscriptions to authenticated;
create policy push_device_read on public.atelier_push_subscriptions for select to authenticated using(user_id=(select auth.uid()));
create policy push_device_delete on public.atelier_push_subscriptions for delete to authenticated using(user_id=(select auth.uid()));
create policy push_device_add on public.atelier_push_subscriptions for insert to authenticated with check(user_id=(select auth.uid()));
create function atelier_internal.push_device_limit() returns trigger language plpgsql security invoker set search_path='' as $$
begin
 perform pg_advisory_xact_lock(hashtextextended(new.user_id::text,0));
 if (select count(*) from public.atelier_push_subscriptions where user_id=new.user_id)>=10 then raise exception 'Maximum de dix appareils';end if;return new;
end $$;
revoke all on function atelier_internal.push_device_limit() from public,anon,authenticated;
create trigger push_device_limit before insert on public.atelier_push_subscriptions for each row execute function atelier_internal.push_device_limit();
create table public.atelier_push_key (id boolean primary key default true check(id), public_key text not null);
alter table public.atelier_push_key enable row level security;
revoke all on public.atelier_push_key from public,anon,authenticated;
grant select on public.atelier_push_key to authenticated;
create policy push_key_read on public.atelier_push_key for select to authenticated using(true);
create table atelier_internal.push_settings(id boolean primary key default true check(id),hook_secret uuid not null,vapid_secret uuid);
revoke all on atelier_internal.push_settings from public,anon,authenticated;
insert into atelier_internal.push_settings(hook_secret) values(vault.create_secret(gen_random_uuid()::text||gen_random_uuid()::text,'atelier_push_worker_token'));
create table atelier_internal.push_deliveries(
 id uuid primary key default gen_random_uuid(),
 notification_id uuid not null references public.atelier_notifications(id) on delete cascade,
 subscription_id uuid not null references public.atelier_push_subscriptions(id) on delete cascade,
 state text not null default 'pending' check(state in ('pending','sending','sent','failed')),
 attempts integer not null default 0,
 next_attempt timestamptz not null default now(),
 lease uuid,
 unique(notification_id,subscription_id)
);
revoke all on atelier_internal.push_deliveries from public,anon,authenticated;
create index push_deliveries_pending_idx on atelier_internal.push_deliveries(state,next_attempt);
-- Do not expose request headers containing the internal webhook token.
revoke all on net.http_request_queue,net._http_response from public,anon,authenticated;
create function atelier_internal.kick_push() returns void language plpgsql security definer set search_path='' as $$
declare token text;
begin
 if not exists(select 1 from public.atelier_push_key) or exists(select 1 from atelier_internal.push_deliveries where state in ('pending','sending') and next_attempt<=now() and attempts<5) then
 select v.decrypted_secret into token from vault.decrypted_secrets v join atelier_internal.push_settings s on s.hook_secret=v.id;
 if token is not null then perform net.http_post(url:='https://yatbdprxbgncdrgjxnip.supabase.co/functions/v1/atelier-push-worker',headers:=jsonb_build_object('Content-Type','application/json','x-atelier-worker-token',token),body:='{}'::jsonb,timeout_milliseconds:=10000);end if;
 end if;
end $$;
revoke all on function atelier_internal.kick_push() from public,anon,authenticated;
create function atelier_internal.emit_notification(p_recipient uuid,p_event text,p_title text,p_body text) returns void language plpgsql security definer set search_path='' as $$
declare n uuid;
begin
 if p_recipient is null then return;end if;
 insert into public.atelier_notifications(recipient_id,event_type,title,body) values(p_recipient,p_event,p_title,p_body) returning id into n;
 insert into atelier_internal.push_deliveries(notification_id,subscription_id) select n,id from public.atelier_push_subscriptions where user_id=p_recipient;
 if found then
 begin perform atelier_internal.kick_push();exception when others then null;end;
 end if;
end $$;
revoke all on function atelier_internal.emit_notification(uuid,text,text,text) from public,anon,authenticated;
create function atelier_internal.notify_activity() returns trigger language plpgsql security definer set search_path='' as $$
declare j record;
begin
 if TG_TABLE_NAME='atelier_bookings' and TG_OP='INSERT' then
 perform atelier_internal.emit_notification(new.artisan_id,'booking','Nouveau rendez-vous','Un particulier a réservé un créneau. Consultez votre agenda.');
 perform atelier_internal.emit_notification(new.customer_id,'booking','Rendez-vous confirmé','Votre réservation a été enregistrée.');
 elsif TG_TABLE_NAME='atelier_quote_requests' then
 if TG_OP='INSERT' then
 perform atelier_internal.emit_notification(new.artisan_id,'quote','Nouvelle demande de devis','Une nouvelle demande est disponible dans votre espace.');
 perform atelier_internal.emit_notification(new.customer_id,'quote','Demande transmise','Votre demande de devis a été enregistrée.');
 elsif new.status is distinct from old.status then
 perform atelier_internal.emit_notification(new.customer_id,'quote_status','Votre demande a évolué','Le statut de votre demande est maintenant : '||new.status||'.');
 end if;
 elsif TG_TABLE_NAME='atelier_jobs' then
 if TG_OP='INSERT' then
 perform atelier_internal.emit_notification(new.customer_id,'job','Nouveau chantier','Un dossier de chantier a été créé pour vous.');
 elsif new.status is distinct from old.status or new.title is distinct from old.title or new.planned_at is distinct from old.planned_at then
 perform atelier_internal.emit_notification(new.customer_id,'job_update','Chantier mis à jour','Votre chantier a été modifié. Statut : '||new.status||'.');
 end if;
 elsif TG_TABLE_NAME='atelier_job_documents' then
 if TG_OP='UPDATE' and new.kind<>'facture_fournisseur' then
 select customer_id into j from public.atelier_jobs where id=new.job_id;
 if new.shared and not old.shared then
 perform atelier_internal.emit_notification(j.customer_id,'document','Nouveau document partagé','Votre artisan a partagé un devis ou une facture.');
 elsif old.shared and not new.shared then
 perform atelier_internal.emit_notification(j.customer_id,'document','Partage modifié','Un document partagé a été retiré.');
 elsif new.shared and (new.status is distinct from old.status or new.reference is distinct from old.reference or new.label is distinct from old.label or new.document_date is distinct from old.document_date or new.amount_ht is distinct from old.amount_ht) then
 perform atelier_internal.emit_notification(j.customer_id,'document','Document mis à jour','Un document de votre chantier a été modifié.');
 end if;end if;
 elsif TG_TABLE_NAME='atelier_professionals' and TG_OP='UPDATE' then
 if new.verified is distinct from old.verified or new.suspended is distinct from old.suspended or new.plan is distinct from old.plan then
 perform atelier_internal.emit_notification(new.user_id,'profile','Profil professionnel mis à jour','Votre profil ou votre formule a été modifié. Consultez votre espace.');
 end if;
 end if;return new;
end $$;
revoke all on function atelier_internal.notify_activity() from public,anon,authenticated;
create trigger atelier_notify_booking after insert on public.atelier_bookings for each row execute function atelier_internal.notify_activity();
create trigger atelier_notify_quote after insert or update on public.atelier_quote_requests for each row execute function atelier_internal.notify_activity();
create trigger atelier_notify_job after insert or update on public.atelier_jobs for each row execute function atelier_internal.notify_activity();
create trigger atelier_notify_doc after update on public.atelier_job_documents for each row execute function atelier_internal.notify_activity();
create trigger atelier_notify_pro after update on public.atelier_professionals for each row execute function atelier_internal.notify_activity();
alter publication supabase_realtime add table public.atelier_notifications;
create function atelier_internal.test_notification() returns void language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null then raise exception 'Connexion requise';end if;
 perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text,1));
 if exists(select 1 from public.atelier_notifications where recipient_id=auth.uid() and event_type='test' and created_at>now()-interval '1 minute') then raise exception 'Un test par minute maximum';end if;
 perform atelier_internal.emit_notification(auth.uid(),'test','Notifications Atelier','Vos notifications de test sont activées.');
end $$;
revoke all on function atelier_internal.test_notification() from public,anon,authenticated;
grant execute on function atelier_internal.test_notification() to authenticated;
create function public.atelier_test_notification() returns void language sql security invoker set search_path='' as $$select atelier_internal.test_notification()$$;
revoke all on function public.atelier_test_notification() from public,anon,authenticated;
grant execute on function public.atelier_test_notification() to authenticated;
-- Worker-only API: secret checked inside the non-exposed schema, RPC restricted to service role.
grant usage on schema atelier_internal to service_role;
create function atelier_internal.push_claim(p_token text,p_public text,p_private text) returns jsonb language plpgsql security definer set search_path='' as $$
declare settings record; secret text; key_private text; key_public text; rows jsonb;
begin
 select s.* into settings from atelier_internal.push_settings s where s.id=true for update;
 select decrypted_secret into secret from vault.decrypted_secrets where id=settings.hook_secret;
 if p_token is null or p_token is distinct from secret then raise exception 'Unauthorized worker';end if;
 if settings.vapid_secret is null then
 if p_public !~ '^[A-Za-z0-9_-]{87}$' or p_private !~ '^[A-Za-z0-9_-]{43}$' then raise exception 'Invalid VAPID keys';end if;
 update atelier_internal.push_settings set vapid_secret=vault.create_secret(p_private,'atelier_vapid_private_key') where id=true returning vapid_secret into settings.vapid_secret;
 insert into public.atelier_push_key(id,public_key) values(true,p_public);
 end if;
 select decrypted_secret into key_private from vault.decrypted_secrets where id=settings.vapid_secret;
 select public_key into key_public from public.atelier_push_key where id=true;
 update atelier_internal.push_deliveries set state='failed' where state in ('pending','sending') and attempts>=5 and next_attempt<=now();
 with picked as (select id from atelier_internal.push_deliveries where state in ('pending','sending') and next_attempt<=now() and attempts<5 order by next_attempt limit 20 for update skip locked),
 claimed as (update atelier_internal.push_deliveries d set state='sending',attempts=d.attempts+1,next_attempt=now()+interval '2 minutes',lease=gen_random_uuid() from picked where d.id=picked.id returning d.*)
 select coalesce(jsonb_agg(jsonb_build_object('id',c.id,'lease',c.lease,'subscription_id',s.id,'endpoint',s.endpoint,'p256dh',s.p256dh,'auth',s.auth_secret,'notification_id',n.id,'title',n.title,'body',n.body)), '[]'::jsonb) into rows from claimed c join public.atelier_push_subscriptions s on s.id=c.subscription_id join public.atelier_notifications n on n.id=c.notification_id where s.user_id=n.recipient_id;
 return jsonb_build_object('publicKey',key_public,'privateKey',key_private,'deliveries',rows);
end $$;
revoke all on function atelier_internal.push_claim(text,text,text) from public,anon,authenticated;
grant execute on function atelier_internal.push_claim(text,text,text) to service_role;
create function public.atelier_push_claim(p_token text,p_public text,p_private text) returns jsonb language sql security invoker set search_path='' as $$select atelier_internal.push_claim(p_token,p_public,p_private)$$;
revoke all on function public.atelier_push_claim(text,text,text) from public,anon,authenticated;
grant execute on function public.atelier_push_claim(text,text,text) to service_role;
create function atelier_internal.push_finish(p_token text,p_id uuid,p_lease uuid,p_result text) returns void language plpgsql security definer set search_path='' as $$
declare secret text; sub_id uuid;
begin
 select v.decrypted_secret into secret from vault.decrypted_secrets v join atelier_internal.push_settings s on s.hook_secret=v.id;
 if p_token is null or p_token is distinct from secret then raise exception 'Unauthorized worker';end if;
 if p_result='expired' then
 select subscription_id into sub_id from atelier_internal.push_deliveries where id=p_id and lease=p_lease and state='sending';
 if sub_id is not null then delete from public.atelier_push_subscriptions where id=sub_id;end if;
 elsif p_result in ('sent','retry','failed') then
 update atelier_internal.push_deliveries set state=case when p_result='retry' and attempts<5 then 'pending' when p_result='sent' then 'sent' else 'failed' end,next_attempt=now()+make_interval(secs=>least(900,30*attempts*attempts)),lease=null where id=p_id and lease=p_lease and state='sending';
 else raise exception 'Invalid delivery result';end if;
end $$;
revoke all on function atelier_internal.push_finish(text,uuid,uuid,text) from public,anon,authenticated;
grant execute on function atelier_internal.push_finish(text,uuid,uuid,text) to service_role;
create function public.atelier_push_finish(p_token text,p_id uuid,p_lease uuid,p_result text) returns void language sql security invoker set search_path='' as $$select atelier_internal.push_finish(p_token,p_id,p_lease,p_result)$$;
revoke all on function public.atelier_push_finish(text,uuid,uuid,text) from public,anon,authenticated;
grant execute on function public.atelier_push_finish(text,uuid,uuid,text) to service_role;
select cron.schedule('atelier-push-retry','* * * * *','select atelier_internal.kick_push();');
