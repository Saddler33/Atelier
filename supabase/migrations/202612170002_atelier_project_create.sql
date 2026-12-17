alter table public.atelier_projects add column address text not null default '' check(length(address)<=250);
grant insert(address),update(address) on public.atelier_projects to authenticated;
create function public.atelier_project_create(p_data jsonb,p_trades text[]) returns uuid language plpgsql security invoker set search_path='' as $$
declare pid uuid; t text;
begin
 if auth.uid() is null or not atelier_internal.mfa_ok() then raise exception 'Connexion vérifiée requise';end if;
 if coalesce(cardinality(p_trades),0) not between 1 and 15 then raise exception 'Choisissez 1 à 15 métiers';end if;
 insert into public.atelier_projects(customer_id,title,kind,city,postal_code,address,description,area_m2,budget_ttc,desired_start)
 values(auth.uid(),btrim(p_data->>'title'),p_data->>'kind',btrim(p_data->>'city'),p_data->>'postal_code',coalesce(p_data->>'address',''),coalesce(p_data->>'description',''),nullif(p_data->>'area_m2','')::numeric,nullif(p_data->>'budget_ttc','')::numeric,nullif(p_data->>'desired_start','')::date) returning id into pid;
 foreach t in array p_trades loop insert into public.atelier_project_lots(project_id,trade) values(pid,t);end loop;
 return pid;
end $$;
revoke all on function public.atelier_project_create(jsonb,text[]) from public,anon,authenticated;
grant execute on function public.atelier_project_create(jsonb,text[]) to authenticated;
-- Membership must remain tied to an existing, non-cancelled linked job.
create or replace function atelier_internal.project_room_access(rid uuid,accepted_only boolean) returns boolean language sql stable security definer set search_path='' as $$
 select atelier_internal.mfa_ok() and exists(select 1 from public.atelier_project_rooms r where r.id=rid and (r.owner_id=auth.uid() or (r.enabled and exists(select 1 from public.atelier_project_members m where m.room_id=r.id and m.artisan_id=auth.uid() and (m.state='accepted' or (not accepted_only and m.state='invited'))) and exists(select 1 from public.atelier_project_lots l join public.atelier_project_links x on x.lot_id=l.id join public.atelier_jobs j on j.id=x.job_id or j.quote_id=x.quote_id where l.project_id=r.project_id and j.customer_id=r.owner_id and j.artisan_id=auth.uid() and j.status<>'Annulé'))))
$$;