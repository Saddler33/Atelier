-- Payment methods declared by the professional, not payment processing.
alter table public.atelier_professionals add column payment_methods text[] not null default '{}'::text[];
alter table public.atelier_professionals add constraint atelier_payment_methods_allowed check(
 cardinality(payment_methods)<=4 and (cardinality(payment_methods)=0 or array_ndims(payment_methods)=1)
 and array_position(payment_methods,null) is null
 and payment_methods <@ array['cash','cheque','card','transfer']::text[]
 and cardinality(array_positions(payment_methods,'cash'))<=1
 and cardinality(array_positions(payment_methods,'cheque'))<=1
 and cardinality(array_positions(payment_methods,'card'))<=1
 and cardinality(array_positions(payment_methods,'transfer'))<=1
);
grant insert(payment_methods),update(payment_methods) on public.atelier_professionals to authenticated;
