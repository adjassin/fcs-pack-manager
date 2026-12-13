alter table public.sales
  add column if not exists payment_method text;

alter table public.sales
  drop constraint if exists sales_payment_method_check;

alter table public.sales
  add constraint sales_payment_method_check
  check (
    payment_method is null
    or payment_method in (
      'especes',
      'momo_mtn',
      'moov_money',
      'carte_bancaire',
      'virement_bancaire',
      'cheque',
      'autre'
    )
  );

comment on column public.sales.payment_method is
  'Mode de règlement d’une vente comptant. Pour une vente à crédit, le mode est enregistré sur chaque customer_payment.';
