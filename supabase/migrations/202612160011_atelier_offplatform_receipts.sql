-- v0.13: off-platform settlement records, professional charter and compliance category.
create table public.atelier_professional_charter (
 user_id uuid not null references public.atelier_accounts(user_id),
 version text not null check(version='2026-12-v1'),
 accepted_at timestamptz not null default now(),
 primary key(user_id,version)
);
alter table public.atelier_professional_charter enable row level security;
revoke all on public.atelier_professional_charter from public,anon,authenticated;
grant select on public.atelier_professional_charter to authenticated;
grant insert(user_id,version) on public.atelier_professional_charter to authenticated;
create policy charter_read on public.atelier_professional_charter for select to authenticated using(user_id=(select auth.uid()) or exists(select 1 from public.atelier_admins where user_id=(select auth.uid())));
create policy charter_accept on public.atelier_professional_charter for insert to authenticated with check(user_id=(select auth.uid()) and exists(select 1 from public.atelier_accounts a where a.user_id=(select auth.uid()) and a.role='artisan'));
create function atelier_internal.require_charter() returns trigger language plpgsql security invoker set search_path='' as $$
begin
 if auth.uid()=new.user_id and not exists(select 1 from public.atelier_professional_charter where user_id=new.user_id and version='2026-12-v1') then raise exception 'Acceptez la charte professionnelle Atelier avant de créer ou modifier votre profil.';end if;
 return new;
end $$;
revoke all on function atelier_internal.require_charter() from public,anon,authenticated;
create trigger require_charter before insert or update on public.atelier_professionals for each row execute function atelier_internal.require_charter();
create table public.atelier_job_settlements (
 job_id uuid primary key references public.atelier_jobs(id) on delete restrict,
 expected_ttc numeric(14,2) check(expected_ttc>=0),
 billing_mode text not null default 'unspecified' check(billing_mode in ('unspecified','imported','external','forthcoming')),
 billing_reference text not null default '' check(length(billing_reference)<=180),
 updated_at timestamptz not null default now()
);
alter table public.atelier_job_settlements enable row level security;
revoke all on public.atelier_job_settlements from public,anon,authenticated;
grant select on public.atelier_job_settlements to authenticated;
grant insert(job_id,expected_ttc,billing_mode,billing_reference),update(expected_ttc,billing_mode,billing_reference) on public.atelier_job_settlements to authenticated;
create policy settlement_read on public.atelier_job_settlements for select to authenticated using(exists(select 1 from public.atelier_jobs j where j.id=job_id and j.artisan_id=(select auth.uid())));
create policy settlement_insert on public.atelier_job_settlements for insert to authenticated with check(exists(select 1 from public.atelier_jobs j where j.id=job_id and j.artisan_id=(select auth.uid())));
create policy settlement_update on public.atelier_job_settlements for update to authenticated using(exists(select 1 from public.atelier_jobs j where j.id=job_id and j.artisan_id=(select auth.uid()))) with check(exists(select 1 from public.atelier_jobs j where j.id=job_id and j.artisan_id=(select auth.uid())));
create function atelier_internal.settlement_timestamp() returns trigger language plpgsql security invoker set search_path='' as $$begin new.updated_at:=now();return new;end$$;
revoke all on function atelier_internal.settlement_timestamp() from public,anon,authenticated;
create trigger settlement_timestamp before update on public.atelier_job_settlements for each row execute function atelier_internal.settlement_timestamp();
create table public.atelier_job_receipts (
 id uuid primary key default gen_random_uuid(),
 job_id uuid not null references public.atelier_jobs(id) on delete restrict,
 paid_date date not null check(paid_date<=current_date),
 amount_ttc numeric(14,2) not null check(amount_ttc>0),
 method text not null check(method in ('cash','cheque','card','transfer')),
 reference text not null default '' check(length(reference)<=180),
 cash_ack boolean not null default false,
 created_at timestamptz not null default now(),
 voided_at timestamptz,
 void_reason text check(void_reason is null or length(btrim(void_reason)) between 5 and 500)
);
create index job_receipts_idx on public.atelier_job_receipts(job_id,paid_date);
alter table public.atelier_job_receipts enable row level security;
revoke all on public.atelier_job_receipts from public,anon,authenticated;
grant select on public.atelier_job_receipts to authenticated;
grant insert(job_id,paid_date,amount_ttc,method,reference,cash_ack),update(void_reason) on public.atelier_job_receipts to authenticated;
create policy receipt_read on public.atelier_job_receipts for select to authenticated using(exists(select 1 from public.atelier_jobs j where j.id=job_id and j.artisan_id=(select auth.uid())));
create policy receipt_insert on public.atelier_job_receipts for insert to authenticated with check(exists(select 1 from public.atelier_jobs j where j.id=job_id and j.artisan_id=(select auth.uid())));
create policy receipt_void on public.atelier_job_receipts for update to authenticated using(voided_at is null and exists(select 1 from public.atelier_jobs j where j.id=job_id and j.artisan_id=(select auth.uid()))) with check(exists(select 1 from public.atelier_jobs j where j.id=job_id and j.artisan_id=(select auth.uid())));
create function atelier_internal.receipt_validate() returns trigger language plpgsql security invoker set search_path='' as $$
declare cash_total numeric;
begin
 perform pg_advisory_xact_lock(hashtextextended(new.job_id::text,13));
 if TG_OP='UPDATE' then
 if old.voided_at is not null or length(btrim(coalesce(new.void_reason,''))) not between 5 and 500 then raise exception 'Motif de correction requis';end if;
 new.voided_at:=now();return new;
 end if;
 if new.method='cash' then
 select coalesce(sum(amount_ttc),0) into cash_total from public.atelier_job_receipts where job_id=new.job_id and method='cash' and voided_at is null;
 if cash_total+new.amount_ttc>1000 and not new.cash_ack then raise exception 'Le cumul espèces dépasse 1 000 EUR : vérifiez la réglementation applicable et confirmez l’enregistrement fidèle du paiement reçu.';end if;
 end if;return new;
end $$;
revoke all on function atelier_internal.receipt_validate() from public,anon,authenticated;
create trigger receipt_validate before insert or update on public.atelier_job_receipts for each row execute function atelier_internal.receipt_validate();
alter table public.atelier_conduct_reports drop constraint atelier_conduct_reports_category_check;
alter table public.atelier_conduct_reports add constraint atelier_conduct_reports_category_check check(category in ('respect','harassment','discrimination','safety','fraud','payment','commitments','work_quality','property','privacy','misuse','undeclared','other'));
