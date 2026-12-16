-- Atelier 0.6: private reusable email templates and job recipient address.
create table public.atelier_mail_templates (
 user_id uuid not null references public.atelier_professionals(user_id) on delete cascade,
 kind text not null check(kind in ('devis','facture_client')),
 subject_template text not null check(length(btrim(subject_template)) between 1 and 200 and subject_template !~ '[\r\n]'),
 body_template text not null check(length(btrim(body_template)) between 1 and 6000),
 updated_at timestamptz not null default now(),
 primary key(user_id,kind)
);
alter table public.atelier_mail_templates enable row level security;
revoke all on public.atelier_mail_templates from public,anon,authenticated;
grant select on public.atelier_mail_templates to authenticated;
grant insert(user_id,kind,subject_template,body_template),update(subject_template,body_template,updated_at) on public.atelier_mail_templates to authenticated;
create policy mail_template_read on public.atelier_mail_templates for select to authenticated using(user_id=(select auth.uid()));
create policy mail_template_insert on public.atelier_mail_templates for insert to authenticated with check(user_id=(select auth.uid()) and exists(select 1 from public.atelier_professionals p where p.user_id=(select auth.uid()) and p.plan='Premium'));
create policy mail_template_update on public.atelier_mail_templates for update to authenticated using(user_id=(select auth.uid()) and exists(select 1 from public.atelier_professionals p where p.user_id=(select auth.uid()) and p.plan='Premium')) with check(user_id=(select auth.uid()) and exists(select 1 from public.atelier_professionals p where p.user_id=(select auth.uid()) and p.plan='Premium'));
create table public.atelier_job_mail_contacts (
 job_id uuid primary key references public.atelier_jobs(id) on delete cascade,
 recipient_email text not null check(length(recipient_email)<=254 and recipient_email ~ '^[^[:space:]@<>;,]+@[^[:space:]@<>;,]+[.][^[:space:]@<>;,]+$'),
 updated_at timestamptz not null default now()
);
alter table public.atelier_job_mail_contacts enable row level security;
revoke all on public.atelier_job_mail_contacts from public,anon,authenticated;
grant select on public.atelier_job_mail_contacts to authenticated;
grant insert(job_id,recipient_email),update(recipient_email,updated_at) on public.atelier_job_mail_contacts to authenticated;
create policy job_mail_contact_read on public.atelier_job_mail_contacts for select to authenticated using(exists(select 1 from public.atelier_jobs j where j.id=job_id and j.artisan_id=(select auth.uid())));
create policy job_mail_contact_insert on public.atelier_job_mail_contacts for insert to authenticated with check(exists(select 1 from public.atelier_jobs j join public.atelier_professionals p on p.user_id=j.artisan_id where j.id=job_id and j.artisan_id=(select auth.uid()) and p.plan='Premium'));
create policy job_mail_contact_update on public.atelier_job_mail_contacts for update to authenticated using(exists(select 1 from public.atelier_jobs j join public.atelier_professionals p on p.user_id=j.artisan_id where j.id=job_id and j.artisan_id=(select auth.uid()) and p.plan='Premium')) with check(exists(select 1 from public.atelier_jobs j join public.atelier_professionals p on p.user_id=j.artisan_id where j.id=job_id and j.artisan_id=(select auth.uid()) and p.plan='Premium'));
