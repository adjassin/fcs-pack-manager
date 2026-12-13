-- Réceptions partielles des bons de commande fournisseurs.
-- Cette migration doit être appliquée avant le déploiement du frontend associé.

create table if not exists public.purchase_order_receipts (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  purchase_order_id uuid not null references public.purchase_orders(id) on delete restrict,
  purchase_id uuid not null unique references public.purchases(id) on delete restrict,
  received_quantity numeric not null check (received_quantity > 0),
  received_date date not null default current_date,
  notes text,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now()
);

create index if not exists purchase_order_receipts_order_idx
  on public.purchase_order_receipts (organization_id, purchase_order_id, received_date desc);

alter table public.purchase_order_receipts enable row level security;

drop policy if exists purchase_order_receipts_select on public.purchase_order_receipts;
create policy purchase_order_receipts_select
  on public.purchase_order_receipts for select to authenticated
  using (private.has_org_role(organization_id, array['administrateur','gerant_principal','responsable_achats','auditeur']));

drop policy if exists purchase_order_receipts_insert on public.purchase_order_receipts;
create policy purchase_order_receipts_insert
  on public.purchase_order_receipts for insert to authenticated
  with check (
    private.has_org_role(organization_id, array['administrateur','gerant_principal','responsable_achats'])
    and created_by = auth.uid()
    and exists (
      select 1 from public.purchase_orders po
      where po.id = purchase_order_id and po.organization_id = organization_id
    )
    and exists (
      select 1 from public.purchases p
      where p.id = purchase_id and p.organization_id = organization_id
    )
  );

revoke all on public.purchase_order_receipts from anon;
grant select, insert on public.purchase_order_receipts to authenticated;

-- Reconstitue l'historique des commandes déjà réceptionnées avant cette évolution.
insert into public.purchase_order_receipts
  (organization_id, purchase_order_id, purchase_id, received_quantity, received_date, notes, created_by)
select po.organization_id, po.id, p.id, p.quantity, p.purchase_date, p.notes, p.created_by
from public.purchase_orders po
join public.purchases p
  on p.id = po.purchase_id and p.organization_id = po.organization_id
where po.status = 'recu'
  and po.purchase_id is not null
  and p.quantity > 0
on conflict (purchase_id) do nothing;

-- Remplace l'ancienne RPC à réception totale par une RPC à quantité explicite.
drop function if exists public.receive_purchase_order(uuid, uuid, date);

create function public.receive_purchase_order(
  p_organization_id uuid,
  p_order_id uuid,
  p_quantity numeric,
  p_purchase_date date default current_date,
  p_notes text default null
) returns uuid
language plpgsql
security invoker
set search_path = ''
as $function$
declare
  v_order public.purchase_orders%rowtype;
  v_received numeric := 0;
  v_remaining numeric := 0;
  v_purchase_id uuid;
  v_receipt_number integer := 0;
begin
  if auth.uid() is null then
    raise exception 'Authentification requise.';
  end if;
  if not private.has_org_role(p_organization_id, array['administrateur','gerant_principal','responsable_achats']) then
    raise exception 'Droit insuffisant.';
  end if;
  if p_quantity is null or p_quantity <= 0 then
    raise exception 'La quantité reçue doit être supérieure à zéro.';
  end if;

  select * into v_order
  from public.purchase_orders
  where id = p_order_id and organization_id = p_organization_id
  for update;

  if not found then
    raise exception 'Bon de commande introuvable.';
  end if;
  if v_order.status not in ('brouillon','envoye','approuve','partiellement_recu') then
    raise exception 'Ce bon ne peut pas être réceptionné.';
  end if;

  select coalesce(sum(r.received_quantity), 0), count(*)
    into v_received, v_receipt_number
  from public.purchase_order_receipts r
  where r.organization_id = p_organization_id
    and r.purchase_order_id = p_order_id;

  v_remaining := v_order.quantity - v_received;
  if v_remaining <= 0 then
    raise exception 'Ce bon de commande est déjà entièrement réceptionné.';
  end if;
  if p_quantity > v_remaining then
    raise exception 'Quantité supérieure au reliquat restant (%).', v_remaining;
  end if;

  v_purchase_id := public.register_purchase(
    p_organization_id,
    v_order.product_id,
    p_quantity,
    v_order.unit_id,
    v_order.unit_price,
    coalesce(p_purchase_date, current_date),
    v_order.reference,
    v_order.supplier_id,
    coalesce(nullif(trim(p_notes), ''), v_order.notes)
  );

  insert into public.purchase_order_receipts
    (organization_id, purchase_order_id, purchase_id, received_quantity, received_date, notes, created_by)
  values
    (p_organization_id, p_order_id, v_purchase_id, p_quantity,
     coalesce(p_purchase_date, current_date), nullif(trim(p_notes), ''), auth.uid());

  update public.purchase_orders
  set status = case
        when v_received + p_quantity >= v_order.quantity then 'recu'
        else 'partiellement_recu'
      end,
      purchase_id = coalesce(purchase_id, v_purchase_id),
      updated_at = now()
  where id = p_order_id and organization_id = p_organization_id;

  return v_purchase_id;
end;
$function$;

revoke all on function public.receive_purchase_order(uuid, uuid, numeric, date, text) from public;
revoke all on function public.receive_purchase_order(uuid, uuid, numeric, date, text) from anon;
grant execute on function public.receive_purchase_order(uuid, uuid, numeric, date, text) to authenticated;
