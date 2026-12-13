create or replace function public.get_reporting_metrics(p_organization_id uuid)
returns jsonb
language plpgsql
stable
security invoker
set search_path to ''
as $function$
begin
  if auth.uid() is null then
    raise exception 'Authentification requise' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'purchases_total', case when private.has_org_role(p_organization_id,array['administrateur','gerant_principal','responsable_achats','auditeur']) then coalesce((select sum(p.total_amount) from public.purchases p where p.organization_id=p_organization_id and p.status='valide'),0) else null end,
    'purchases_count', case when private.has_org_role(p_organization_id,array['administrateur','gerant_principal','responsable_achats','auditeur']) then coalesce((select count(*) from public.purchases p where p.organization_id=p_organization_id and p.status='valide'),0) else null end,
    'sales_total', case when private.has_org_role(p_organization_id,array['administrateur','gerant_principal','commercial','auditeur']) then coalesce((select sum(s.total_amount) from public.sales s where s.organization_id=p_organization_id and s.status='valide'),0) else null end,
    'sales_count', case when private.has_org_role(p_organization_id,array['administrateur','gerant_principal','commercial','auditeur']) then coalesce((select count(*) from public.sales s where s.organization_id=p_organization_id and s.status='valide'),0) else null end,
    'receipts_total', case when private.has_org_role(p_organization_id,array['administrateur','gerant_principal','auditeur']) then coalesce((select sum(f.amount) from public.finance_entries f where f.organization_id=p_organization_id and f.entry_type='recette'),0) else null end,
    'expenses_total', case when private.has_org_role(p_organization_id,array['administrateur','gerant_principal','auditeur']) then coalesce((select sum(f.amount) from public.finance_entries f where f.organization_id=p_organization_id and f.entry_type='depense'),0) else null end,
    'finance_count', case when private.has_org_role(p_organization_id,array['administrateur','gerant_principal','auditeur']) then coalesce((select count(*) from public.finance_entries f where f.organization_id=p_organization_id),0) else null end,
    'stock_movements_count', case when private.has_org_role(p_organization_id,array['administrateur','gerant_principal','auditeur']) then coalesce((select count(*) from public.stock_movements m where m.organization_id=p_organization_id),0) else null end,
    'production_batches_count', case when private.has_org_role(p_organization_id,array['administrateur','gerant_principal','responsable_production','auditeur']) then coalesce((select count(*) from public.production_batches b where b.organization_id=p_organization_id),0) else null end
  );
end;
$function$;

revoke all on function public.get_reporting_metrics(uuid) from public, anon;
grant execute on function public.get_reporting_metrics(uuid) to authenticated;
