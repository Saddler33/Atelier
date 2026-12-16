-- Use disposable webhook challenges instead of passing a reusable secret to pg_net.
create table atelier_internal.push_challenges(token text primary key,expires_at timestamptz not null);
revoke all on atelier_internal.push_challenges from public,anon,authenticated;
create or replace function atelier_internal.kick_push() returns void language plpgsql security definer set search_path='' as $$
declare token text;
begin
 delete from atelier_internal.push_challenges where expires_at<=now();
 if not exists(select 1 from public.atelier_push_key) or exists(select 1 from atelier_internal.push_deliveries where state in ('pending','sending') and next_attempt<=now() and attempts<5) then
 token:=gen_random_uuid()::text||gen_random_uuid()::text;
 insert into atelier_internal.push_challenges values(token,now()+interval '2 minutes');
 perform net.http_post(url:='https://yatbdprxbgncdrgjxnip.supabase.co/functions/v1/atelier-push-worker',headers:=jsonb_build_object('Content-Type','application/json','x-atelier-worker-token',token),body:='{}'::jsonb,timeout_milliseconds:=10000);
 end if;
end $$;
create or replace function atelier_internal.push_claim(p_token text,p_public text,p_private text) returns jsonb language plpgsql security definer set search_path='' as $$
declare settings record; secret text; key_private text; key_public text; rows jsonb;
begin
 delete from atelier_internal.push_challenges where token=p_token and expires_at>now();
 if not found then raise exception 'Unauthorized worker';end if;
 select s.* into settings from atelier_internal.push_settings s where s.id=true for update;
 select decrypted_secret into secret from vault.decrypted_secrets where id=settings.hook_secret;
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
 return jsonb_build_object('publicKey',key_public,'privateKey',key_private,'finishToken',secret,'deliveries',rows);
end $$;
-- Rotate reusable internal finish token (never place it in pg_net).
update atelier_internal.push_settings set hook_secret=vault.create_secret(gen_random_uuid()::text||gen_random_uuid()::text,'atelier_push_finish_token') where id=true;
