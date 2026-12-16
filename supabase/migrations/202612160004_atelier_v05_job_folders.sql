-- Atelier 0.5: job folders, imported documents and private direct costs.
create table public.atelier_job_documents (
 id uuid primary key default gen_random_uuid(),
 job_id uuid not null references public.atelier_jobs(id) on delete restrict,
 kind text not null check(kind in ('devis','facture_client','facture_fournisseur')),
 reference text not null check(length(btrim(reference)) between 1 and 120),
 label text not null check(length(btrim(label)) between 1 and 180),
 document_date date not null default current_date,
 amount_ht numeric(14,2) not null check(amount_ht>=0),
 status text not null,
 file_name text check(file_name is null or length(file_name) between 1 and 240),
 shared boolean not null default false,
 created_at timestamptz not null default now(),
 check((kind='devis' and status in ('Brouillon','Envoyé','Accepté','Refusé','Annulé')) or
 (kind='facture_client' and status in ('Brouillon','Émise','Payée','Annulée')) or
 (kind='facture_fournisseur' and status in ('Enregistrée','Payée','Annulée'))),
 check(not shared or (kind<>'facture_fournisseur' and file_name is not null))
);
create unique index atelier_job_document_reference_idx on public.atelier_job_documents(job_id,kind,lower(btrim(reference)),lower(btrim(label))) where kind='facture_fournisseur';
create unique index atelier_job_client_reference_idx on public.atelier_job_documents(job_id,kind,lower(btrim(reference))) where kind<>'facture_fournisseur';
create index atelier_job_docs_job_idx on public.atelier_job_documents(job_id);
alter table public.atelier_job_documents enable row level security;
revoke all on public.atelier_job_documents from anon,authenticated;
grant select on public.atelier_job_documents to authenticated;
grant insert(id,job_id,kind,reference,label,document_date,amount_ht,status,file_name) on public.atelier_job_documents to authenticated;
grant update(reference,label,document_date,amount_ht,status,file_name,shared) on public.atelier_job_documents to authenticated;
create policy job_docs_read on public.atelier_job_documents for select to authenticated using(exists(select 1 from public.atelier_jobs j where j.id=job_id and (j.artisan_id=(select auth.uid()) or (j.customer_id=(select auth.uid()) and shared and kind<>'facture_fournisseur'))));
create policy job_docs_create on public.atelier_job_documents for insert to authenticated with check(not shared and exists(select 1 from public.atelier_jobs j join public.atelier_professionals p on p.user_id=j.artisan_id where j.id=job_id and j.artisan_id=(select auth.uid()) and (file_name is null or kind='facture_fournisseur' or p.plan='Premium')));
create policy job_docs_update on public.atelier_job_documents for update to authenticated using(exists(select 1 from public.atelier_jobs j where j.id=job_id and j.artisan_id=(select auth.uid()))) with check(exists(select 1 from public.atelier_jobs j where j.id=job_id and j.artisan_id=(select auth.uid())));
create function atelier_internal.protect_job_document() returns trigger language plpgsql security invoker set search_path='' as $$
begin
 if old.file_name is not null and new.file_name is distinct from old.file_name then raise exception 'Le fichier associé ne peut pas être remplacé'; end if;
 if ((new.file_name is distinct from old.file_name and new.kind<>'facture_fournisseur') or (new.shared and not old.shared)) and not exists(select 1 from public.atelier_jobs j join public.atelier_professionals p on p.user_id=j.artisan_id where j.id=new.job_id and j.artisan_id=auth.uid() and p.plan='Premium') then raise exception 'Fonction réservée à Premium'; end if;
 return new;
end $$;
revoke all on function atelier_internal.protect_job_document() from public,anon,authenticated;
create trigger protect_job_document before update on public.atelier_job_documents for each row execute function atelier_internal.protect_job_document();
create table public.atelier_job_costs (
 id uuid primary key default gen_random_uuid(),
 job_id uuid not null references public.atelier_jobs(id) on delete restrict,
 kind text not null check(kind in ('fourniture','main_oeuvre','autre')),
 label text not null check(length(btrim(label)) between 1 and 180),
 cost_date date not null default current_date,
 quantity numeric(12,3) not null check(quantity>0),
 unit_cost_ht numeric(14,2) not null check(unit_cost_ht>=0),
 already_in_supplier_invoice boolean not null default false,
 created_at timestamptz not null default now(),
 check(not already_in_supplier_invoice or kind='fourniture')
);
create index atelier_job_costs_job_idx on public.atelier_job_costs(job_id);
alter table public.atelier_job_costs enable row level security;
revoke all on public.atelier_job_costs from anon,authenticated;
grant select,delete on public.atelier_job_costs to authenticated;
grant insert(job_id,kind,label,cost_date,quantity,unit_cost_ht,already_in_supplier_invoice) on public.atelier_job_costs to authenticated;
grant update(label,cost_date,quantity,unit_cost_ht,already_in_supplier_invoice) on public.atelier_job_costs to authenticated;
create policy job_costs_read on public.atelier_job_costs for select to authenticated using(exists(select 1 from public.atelier_jobs j where j.id=job_id and j.artisan_id=(select auth.uid())));
create policy job_costs_create on public.atelier_job_costs for insert to authenticated with check(exists(select 1 from public.atelier_jobs j where j.id=job_id and j.artisan_id=(select auth.uid())));
create policy job_costs_update on public.atelier_job_costs for update to authenticated using(exists(select 1 from public.atelier_jobs j where j.id=job_id and j.artisan_id=(select auth.uid()))) with check(exists(select 1 from public.atelier_jobs j where j.id=job_id and j.artisan_id=(select auth.uid())));
create policy job_costs_delete on public.atelier_job_costs for delete to authenticated using(exists(select 1 from public.atelier_jobs j where j.id=job_id and j.artisan_id=(select auth.uid())));
create view public.atelier_job_financials with (security_invoker=true) as
select j.id as job_id,
 coalesce(d.invoiced,0) as invoiced_ht,coalesce(d.paid,0) as paid_ht,
 coalesce(d.supplier,0) as supplier_ht,coalesce(c.materials,0) as materials_ht,
 coalesce(c.labor,0) as labor_ht,coalesce(c.other,0) as other_ht,coalesce(c.hours,0) as hours,
 coalesce(d.invoiced,0)-coalesce(d.supplier,0)-coalesce(c.materials,0)-coalesce(c.labor,0)-coalesce(c.other,0) as margin_ht,
 case when d.invoiced>0 then round(100*(d.invoiced-coalesce(d.supplier,0)-coalesce(c.materials,0)-coalesce(c.labor,0)-coalesce(c.other,0))/d.invoiced,2) else null end as margin_rate
from public.atelier_jobs j
left join lateral (select sum(amount_ht) filter(where kind='facture_client' and status in ('Émise','Payée')) as invoiced,
 sum(amount_ht) filter(where kind='facture_client' and status='Payée') as paid,
 sum(amount_ht) filter(where kind='facture_fournisseur' and status in ('Enregistrée','Payée')) as supplier from public.atelier_job_documents where job_id=j.id) d on true
left join lateral (select sum(round(quantity*unit_cost_ht,2)) filter(where kind='fourniture' and not already_in_supplier_invoice) as materials,
 sum(round(quantity*unit_cost_ht,2)) filter(where kind='main_oeuvre') as labor,
 sum(round(quantity*unit_cost_ht,2)) filter(where kind='autre') as other,
 sum(quantity) filter(where kind='main_oeuvre') as hours from public.atelier_job_costs where job_id=j.id) c on true
where j.artisan_id=(select auth.uid());
revoke all on public.atelier_job_financials from public,anon,authenticated;
grant select on public.atelier_job_financials to authenticated;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('atelier-job-documents','atelier-job-documents',false,20971520,array['application/pdf','image/jpeg','image/png','image/webp','image/heic','image/heif']);
create policy job_document_files_read on storage.objects for select to authenticated using(bucket_id='atelier-job-documents' and storage.filename(name)='document' and exists(select 1 from public.atelier_job_documents d where d.job_id::text=(storage.foldername(name))[1] and d.id::text=(storage.foldername(name))[2] and d.file_name is not null));
create policy job_document_files_insert on storage.objects for insert to authenticated with check(bucket_id='atelier-job-documents' and storage.filename(name)='document' and array_length(storage.foldername(name),1)=2 and exists(select 1 from public.atelier_job_documents d join public.atelier_jobs j on j.id=d.job_id join public.atelier_professionals p on p.user_id=j.artisan_id where d.job_id::text=(storage.foldername(name))[1] and d.id::text=(storage.foldername(name))[2] and d.file_name is not null and j.artisan_id=(select auth.uid()) and (d.kind='facture_fournisseur' or p.plan='Premium')));
alter publication supabase_realtime add table public.atelier_job_documents;
