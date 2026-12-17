-- Informational alerts to the project owner; never change any appointments.
create function atelier_internal.project_lot_alert() returns trigger language plpgsql security definer set search_path='' as $$
declare p public.atelier_projects%rowtype; committed numeric; previous numeric;
begin
 select * into p from public.atelier_projects where id=new.project_id;
 if not found or p.archived then return new;end if;
 select coalesce(sum(committed_ttc),0) into committed from public.atelier_project_lots where project_id=p.id;
 previous:=committed-coalesce(new.committed_ttc,0);
 if TG_OP='UPDATE' then previous:=previous+coalesce(old.committed_ttc,0);end if;
 if p.budget_ttc is not null and committed>p.budget_ttc and previous<=p.budget_ttc then
 perform atelier_internal.emit_notification(p.customer_id,'project_alert','Budget prévisionnel dépassé','Les engagements TTC saisis dépassent le budget de votre projet. Vérifiez vos montants.');
 end if;
 if TG_OP='UPDATE' then
 if new.start_date is not distinct from old.start_date and new.end_date is not distinct from old.end_date and new.predecessor_id is not distinct from old.predecessor_id then return new;end if;
 end if;
 if exists(select 1 from public.atelier_project_lots l join public.atelier_project_lots pred on pred.id=l.predecessor_id where l.project_id=p.id and (l.id=new.id or pred.id=new.id) and l.start_date<=pred.end_date) then
 perform atelier_internal.emit_notification(p.customer_id,'project_alert','Planning à confirmer','Deux lots liés présentent un chevauchement prévisionnel. Confirmez les dates avec les professionnels concernés.');
 end if;
 return new;
end $$;
revoke all on function atelier_internal.project_lot_alert() from public,anon,authenticated;
create trigger project_lot_alert after insert or update on public.atelier_project_lots for each row execute function atelier_internal.project_lot_alert();
create function atelier_internal.project_budget_alert() returns trigger language plpgsql security definer set search_path='' as $$
declare committed numeric;
begin
 if new.archived or new.budget_ttc is null or new.budget_ttc is not distinct from old.budget_ttc then return new;end if;
 select coalesce(sum(committed_ttc),0) into committed from public.atelier_project_lots where project_id=new.id;
 if committed>new.budget_ttc and (old.budget_ttc is null or committed<=old.budget_ttc) then perform atelier_internal.emit_notification(new.customer_id,'project_alert','Budget prévisionnel dépassé','Les engagements TTC saisis dépassent votre nouveau budget. Vérifiez vos montants.');end if;
 return new;
end $$;
revoke all on function atelier_internal.project_budget_alert() from public,anon,authenticated;
create trigger project_budget_alert after update of budget_ttc on public.atelier_projects for each row execute function atelier_internal.project_budget_alert();
create function atelier_internal.project_job_alert() returns trigger language plpgsql security definer set search_path='' as $$
declare p record;
begin
 if new.planned_at is not distinct from old.planned_at or new.planned_at is null or new.status='Annulé' then return new;end if;
 for p in select distinct pr.id,pr.customer_id from public.atelier_projects pr join public.atelier_project_lots l on l.project_id=pr.id join public.atelier_project_links x on x.lot_id=l.id where pr.customer_id=new.customer_id and not pr.archived and (x.job_id=new.id or x.quote_id=new.quote_id) and ((new.planned_at at time zone 'Europe/Paris')::date>l.end_date or exists(select 1 from public.atelier_project_lots n where n.predecessor_id=l.id and n.start_date<=(new.planned_at at time zone 'Europe/Paris')::date)) loop
 perform atelier_internal.emit_notification(p.customer_id,'project_alert','Date de chantier à vérifier','Une date enregistrée par un artisan peut être incompatible avec votre planning indicatif. Contactez les professionnels ; aucun rendez-vous n’a été déplacé par Atelier.');
 end loop;return new;
end $$;
revoke all on function atelier_internal.project_job_alert() from public,anon,authenticated;
create trigger project_job_alert after update of planned_at on public.atelier_jobs for each row execute function atelier_internal.project_job_alert();
-- Reduce exposure of invitation states to their owner and the invited artisan.
drop policy member_read on public.atelier_project_members;
create policy member_read on public.atelier_project_members for select to authenticated using(artisan_id=auth.uid() or exists(select 1 from public.atelier_project_rooms r where r.id=room_id and r.owner_id=auth.uid()) or (state='accepted' and atelier_internal.project_room_access(room_id,true)));
