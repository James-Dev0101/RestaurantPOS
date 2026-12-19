-- Read-only deployment checks. Every row should return true.
select 'Owner policies and row security' as check_name,
  count(*) = 2 and bool_and(c.relrowsecurity and p.polqual is not null) as passed
from pg_class c
join pg_policy p on p.polrelid = c.oid
where (c.oid, p.polname) in (
  ('public.pos_menu'::regclass, 'own_menu'),
  ('public.pos_orders'::regclass, 'own_orders')
)
union all
select 'Anonymous access blocked',
  not has_any_column_privilege('anon', 'public.pos_menu', 'SELECT,INSERT,UPDATE')
  and not has_any_column_privilege('anon', 'public.pos_orders', 'SELECT,INSERT,UPDATE')
  and not has_table_privilege('anon', 'public.pos_menu', 'DELETE,TRUNCATE')
  and not has_table_privilege('anon', 'public.pos_orders', 'DELETE,TRUNCATE')
union all
select 'Orders writable only through functions by app users',
  has_table_privilege('authenticated', 'public.pos_orders', 'SELECT')
  and not has_any_column_privilege('authenticated', 'public.pos_orders', 'INSERT,UPDATE')
  and not has_table_privilege('authenticated', 'public.pos_orders', 'DELETE,TRUNCATE')
union all
select 'Menu editing without owner reassignment',
  has_table_privilege('authenticated', 'public.pos_menu', 'SELECT')
  and has_column_privilege('authenticated','public.pos_menu','name','INSERT')
  and has_column_privilege('authenticated','public.pos_menu','cents','INSERT')
  and has_column_privilege('authenticated','public.pos_menu','available','UPDATE')
  and not has_column_privilege('authenticated','public.pos_menu','owner_id','UPDATE,INSERT')
union all
select 'Dashboard functions restricted to signed-in clients',
  bool_and(has_function_privilege('authenticated', signature, 'EXECUTE')
    and not has_function_privilege('anon', signature, 'EXECUTE'))
from (values ('public.pos_snapshot()'), ('public.pos_place(uuid,text,jsonb)'),
             ('public.pos_close(uuid,text)')) as rpc(signature);
