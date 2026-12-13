-- Restrict sensitive operational and pricing data to the roles that need it.
drop policy if exists product_cost_inputs_select on public.product_cost_inputs;
create policy product_cost_inputs_select on public.product_cost_inputs for select to authenticated
using (private.has_org_role(organization_id,array['administrateur','gerant_principal']));

drop policy if exists price_history_select on public.product_price_history;
create policy price_history_select on public.product_price_history for select to authenticated
using (private.has_org_role(organization_id,array['administrateur','gerant_principal']));

drop policy if exists product_prices_select on public.product_prices;
create policy product_prices_select on public.product_prices for select to authenticated
using (private.has_org_role(organization_id,array['administrateur','gerant_principal','commercial']));

drop policy if exists pricing_settings_select on public.organization_pricing_settings;
create policy pricing_settings_select on public.organization_pricing_settings for select to authenticated
using (private.has_org_role(organization_id,array['administrateur','gerant_principal','commercial']));

drop policy if exists organization_settings_select on public.organization_settings;
create policy organization_settings_select on public.organization_settings for select to authenticated
using (private.has_org_role(organization_id,array['administrateur','gerant_principal']));

drop policy if exists warehouse_balances_select on public.warehouse_stock_balances;
create policy warehouse_balances_select on public.warehouse_stock_balances for select to authenticated
using (private.has_org_role(organization_id,array['administrateur','gerant_principal','magasinier','auditeur']));
