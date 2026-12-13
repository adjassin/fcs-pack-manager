drop policy if exists customer_payments_insert on public.customer_payments;
create policy customer_payments_insert on public.customer_payments for insert to authenticated with check (
 private.has_org_role(organization_id,array['administrateur','gerant_principal','commercial','comptable']) and created_by=(select auth.uid())
);
drop policy if exists stock_movements_insert on public.stock_movements;
create policy stock_movements_insert on public.stock_movements for insert to authenticated with check (
 created_by=(select auth.uid()) and (
  private.has_org_role(organization_id,array['administrateur','gerant_principal'])
  or (movement_type in ('approvisionnement','annulation_approvisionnement') and private.has_org_role(organization_id,array['responsable_achats']))
  or (movement_type in ('vente','annulation_vente') and private.has_org_role(organization_id,array['commercial']))
  or (movement_type not in ('approvisionnement','vente','production_consommation','production_finition','annulation_approvisionnement','annulation_vente') and private.has_org_role(organization_id,array['magasinier']))
  or (movement_type in ('production_consommation','production_finition') and private.has_org_role(organization_id,array['responsable_production','operateur_production']))
 )
);
drop policy if exists finance_entries_insert on public.finance_entries;
create policy finance_entries_insert on public.finance_entries for insert to authenticated with check (
 created_by=(select auth.uid()) and (
  private.has_org_role(organization_id,array['comptable','administrateur','gerant_principal'])
  or (category='Règlement client' and private.has_org_role(organization_id,array['commercial']))
 )
);
alter function public.register_packaged_sale_credit(uuid,uuid,uuid,text,numeric,date,text,uuid,text,date) security invoker;
alter function public.record_customer_payment(uuid,uuid,numeric,date,text,text,text) security invoker;
alter function public.cancel_customer_sale(uuid,uuid,text) security invoker;
alter function public.cancel_supplier_purchase(uuid,uuid,text) security invoker;
