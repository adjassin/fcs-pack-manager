alter table public.sales
  add column if not exists payment_mode text not null default 'comptant',
  add column if not exists due_date date;

do $$ begin
  if not exists (select 1 from pg_constraint where conname='sales_payment_mode_check') then
    alter table public.sales add constraint sales_payment_mode_check check (payment_mode in ('comptant','credit'));
  end if;
end $$;

create table if not exists public.customer_payments (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  sale_id uuid not null references public.sales(id) on delete restrict,
  customer_id uuid references public.partners(id) on delete restrict,
  amount numeric(18,2) not null check (amount > 0),
  paid_at date not null default current_date,
  payment_method text,
  reference text,
  notes text,
  created_by uuid default auth.uid() references auth.users(id),
  created_at timestamptz not null default now()
);
create index if not exists customer_payments_org_sale_idx on public.customer_payments(organization_id,sale_id,paid_at);
create index if not exists sales_org_customer_due_idx on public.sales(organization_id,customer_id,due_date) where status='valide';
alter table public.customer_payments enable row level security;
drop policy if exists customer_payments_select on public.customer_payments;
create policy customer_payments_select on public.customer_payments for select to authenticated using (private.has_org_role(organization_id,array['administrateur','gerant_principal','commercial','comptable','auditeur']));
drop policy if exists customer_payments_insert on public.customer_payments;
create policy customer_payments_insert on public.customer_payments for insert to authenticated with check (private.has_org_role(organization_id,array['administrateur','gerant_principal','commercial','comptable']) and created_by=auth.uid());
revoke all on public.customer_payments from anon;
grant select,insert on public.customer_payments to authenticated;

create or replace function public.register_packaged_sale_credit(p_organization_id uuid,p_product_id uuid,p_packaging_id uuid,p_pricing_type text,p_quantity numeric,p_sale_date date,p_reference text,p_customer_id uuid,p_notes text,p_due_date date)
returns uuid language plpgsql security definer set search_path=''
as $$
declare v_id uuid; v_kg numeric; v_price numeric;
begin
 if auth.uid() is null then raise exception 'Authentification requise.'; end if;
 if not private.has_org_role(p_organization_id,array['administrateur','gerant_principal','commercial']) then raise exception 'Droit insuffisant pour enregistrer une vente.'; end if;
 if p_quantity is null or p_quantity<=0 or p_pricing_type not in ('detail','gros') then raise exception 'Quantité ou type de prix invalide.'; end if;
 if p_due_date is null then raise exception 'Une date d’échéance est obligatoire pour une vente à crédit.'; end if;
 select pk.equivalent_kg,pp.amount into v_kg,v_price from public.product_packagings pk join public.product_prices pp on pp.packaging_id=pk.id and pp.product_id=pk.product_id
 where pk.id=p_packaging_id and pk.product_id=p_product_id and pk.organization_id=p_organization_id and pk.active and pp.organization_id=p_organization_id and pp.currency_code='XOF' and pp.price_status='valide' and pp.price_type=p_pricing_type;
 if not found or v_kg is null then raise exception 'Conditionnement ou tarif valide introuvable.'; end if;
 if p_customer_id is null or not exists(select 1 from public.partners where id=p_customer_id and organization_id=p_organization_id and active and partner_type in ('client','mixte')) then raise exception 'Un client actif est obligatoire pour une vente à crédit.'; end if;
 insert into public.sales(organization_id,customer_id,reference,sale_date,product_id,quantity,unit_id,quantity_kg,unit_price,total_amount,status,notes,created_by,packaging_id,pricing_type,payment_mode,due_date)
 values(p_organization_id,p_customer_id,nullif(trim(p_reference),''),coalesce(p_sale_date,current_date),p_product_id,p_quantity,null,p_quantity*v_kg,v_price,p_quantity*v_price,'valide',p_notes,auth.uid(),p_packaging_id,p_pricing_type,'credit',p_due_date) returning id into v_id;
 insert into public.stock_movements(organization_id,product_id,direction,movement_type,quantity_kg,unit_id,reference,notes,affects_stock,created_by)
 values(p_organization_id,p_product_id,'sortie','vente',p_quantity*v_kg,null,nullif(trim(p_reference),''),'Vente conditionnée '||v_id::text,true,auth.uid());
 return v_id;
end $$;

create or replace function public.record_customer_payment(p_organization_id uuid,p_sale_id uuid,p_amount numeric,p_paid_at date default current_date,p_payment_method text default null,p_reference text default null,p_notes text default null)
returns uuid language plpgsql security definer set search_path=''
as $$
declare v_payment_id uuid; v_sale public.sales%rowtype; v_paid numeric;
begin
 if auth.uid() is null then raise exception 'Authentification requise.'; end if;
 if not private.has_org_role(p_organization_id,array['administrateur','gerant_principal','commercial','comptable']) then raise exception 'Droit insuffisant pour enregistrer un règlement.'; end if;
 if p_amount is null or p_amount<=0 then raise exception 'Le montant du règlement doit être positif.'; end if;
 select * into v_sale from public.sales where id=p_sale_id and organization_id=p_organization_id and status='valide' for update;
 if not found then raise exception 'Vente introuvable ou déjà annulée.'; end if;
 if v_sale.payment_mode<>'credit' then raise exception 'Cette vente n’est pas une vente à crédit.'; end if;
 select coalesce(sum(amount),0) into v_paid from public.customer_payments where sale_id=p_sale_id and organization_id=p_organization_id;
 if v_paid+p_amount>v_sale.total_amount then raise exception 'Le règlement dépasse le solde restant (% FCFA).',v_sale.total_amount-v_paid; end if;
 insert into public.customer_payments(organization_id,sale_id,customer_id,amount,paid_at,payment_method,reference,notes,created_by)
 values(p_organization_id,p_sale_id,v_sale.customer_id,p_amount,coalesce(p_paid_at,current_date),nullif(trim(p_payment_method),''),nullif(trim(p_reference),''),nullif(trim(p_notes),''),auth.uid()) returning id into v_payment_id;
 insert into public.finance_entries(organization_id,entry_date,entry_type,category,description,amount,payment_method,reference,partner_id,created_by)
 values(p_organization_id,coalesce(p_paid_at,current_date),'recette','Règlement client','Règlement vente '||coalesce(v_sale.reference,p_sale_id::text),p_amount,nullif(trim(p_payment_method),''),coalesce(nullif(trim(p_reference),''),'PAY-'||v_payment_id::text),v_sale.customer_id,auth.uid());
 return v_payment_id;
end $$;

create or replace function public.cancel_customer_sale(p_organization_id uuid,p_sale_id uuid,p_reason text)
returns void language plpgsql security definer set search_path=''
as $$
declare v_sale public.sales%rowtype; v_movement public.stock_movements%rowtype; v_paid numeric;
begin
 if auth.uid() is null then raise exception 'Authentification requise.'; end if;
 if not private.has_org_role(p_organization_id,array['administrateur','gerant_principal','commercial']) then raise exception 'Droit insuffisant pour annuler cette vente.'; end if;
 select * into v_sale from public.sales where id=p_sale_id and organization_id=p_organization_id for update;
 if not found or v_sale.status<>'valide' then raise exception 'Vente introuvable ou déjà annulée.'; end if;
 select coalesce(sum(amount),0) into v_paid from public.customer_payments where sale_id=p_sale_id and organization_id=p_organization_id;
 if v_paid>0 then raise exception 'Cette vente a déjà reçu un règlement. Enregistrez d’abord un remboursement validé avant son annulation.'; end if;
 select * into v_movement from public.stock_movements where organization_id=p_organization_id and product_id=v_sale.product_id and movement_type='vente' and notes like '%'||p_sale_id::text||'%' order by movement_date desc limit 1;
 if not found then raise exception 'Mouvement de stock d’origine introuvable : annulation bloquée pour protéger le stock.'; end if;
 insert into public.stock_movements(organization_id,product_id,warehouse_id,direction,movement_type,quantity_kg,reference,notes,affects_stock,created_by)
 values(p_organization_id,v_sale.product_id,v_movement.warehouse_id,'entree','annulation_vente',v_sale.quantity_kg,v_sale.reference,'Annulation vente '||p_sale_id::text||' — '||coalesce(nullif(trim(p_reason),''),'Sans motif'),true,auth.uid());
 update public.sales set status='annule',notes=concat_ws(E'\n',notes,'Annulée : '||coalesce(nullif(trim(p_reason),''),'Sans motif')) where id=p_sale_id;
end $$;

create or replace function public.cancel_supplier_purchase(p_organization_id uuid,p_purchase_id uuid,p_reason text)
returns void language plpgsql security definer set search_path=''
as $$
declare v_purchase public.purchases%rowtype; v_movement public.stock_movements%rowtype;
begin
 if auth.uid() is null then raise exception 'Authentification requise.'; end if;
 if not private.has_org_role(p_organization_id,array['administrateur','gerant_principal','responsable_achats']) then raise exception 'Droit insuffisant pour annuler cet approvisionnement.'; end if;
 select * into v_purchase from public.purchases where id=p_purchase_id and organization_id=p_organization_id for update;
 if not found or v_purchase.status<>'valide' then raise exception 'Approvisionnement introuvable ou déjà annulé.'; end if;
 select * into v_movement from public.stock_movements where organization_id=p_organization_id and product_id=v_purchase.product_id and movement_type='approvisionnement' and notes like '%'||p_purchase_id::text||'%' order by movement_date desc limit 1;
 if not found then raise exception 'Mouvement de stock d’origine introuvable : annulation bloquée pour protéger le stock.'; end if;
 insert into public.stock_movements(organization_id,product_id,warehouse_id,direction,movement_type,quantity_kg,unit_id,reference,notes,affects_stock,created_by)
 values(p_organization_id,v_purchase.product_id,v_movement.warehouse_id,'sortie','annulation_approvisionnement',v_purchase.quantity_kg,v_purchase.unit_id,v_purchase.reference,'Annulation approvisionnement '||p_purchase_id::text||' — '||coalesce(nullif(trim(p_reason),''),'Sans motif'),true,auth.uid());
 update public.purchases set status='annule',notes=concat_ws(E'\n',notes,'Annulée : '||coalesce(nullif(trim(p_reason),''),'Sans motif')) where id=p_purchase_id;
end $$;

revoke all on function public.register_packaged_sale_credit(uuid,uuid,uuid,text,numeric,date,text,uuid,text,date) from public,anon;
revoke all on function public.record_customer_payment(uuid,uuid,numeric,date,text,text,text) from public,anon;
revoke all on function public.cancel_customer_sale(uuid,uuid,text) from public,anon;
revoke all on function public.cancel_supplier_purchase(uuid,uuid,text) from public,anon;
grant execute on function public.register_packaged_sale_credit(uuid,uuid,uuid,text,numeric,date,text,uuid,text,date) to authenticated;
grant execute on function public.record_customer_payment(uuid,uuid,numeric,date,text,text,text) to authenticated;
grant execute on function public.cancel_customer_sale(uuid,uuid,text) to authenticated;
grant execute on function public.cancel_supplier_purchase(uuid,uuid,text) to authenticated;
