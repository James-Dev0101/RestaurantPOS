-- Retain movement references and ticket history. Allow reusing deleted names.
alter table public.pos_menu add column archived boolean not null default false;
alter table public.pos_stock add column archived boolean not null default false;
grant update(archived) on public.pos_menu, public.pos_stock to authenticated;
drop index public.pos_menu_names;
drop index public.stock_names;
create unique index pos_menu_names on public.pos_menu(owner_id,lower(btrim(name))) where not archived;
create unique index stock_names on public.pos_stock(owner_id,lower(btrim(name))) where not archived;

create function pos_private.archive_item() returns trigger
language plpgsql security invoker set search_path='' as $$
declare item_name text;
begin
 if old.archived then raise exception 'Item deleted'; end if;
 if not new.archived then return new; end if;
 if tg_table_name='pos_menu' then
   item_name:=old.name;
   new.available:=false;
   new.photo_path:=null;
 else
   select name into item_name from public.pos_menu where id=old.dish_id and owner_id=old.owner_id;
   new.dish_id:=null;
 end if;
 if item_name is not null and exists(
   select from public.pos_orders where owner_id=old.owner_id and status='open'
    and lines @> jsonb_build_array(jsonb_build_object('name',item_name))
 ) then raise exception 'Item on open order'; end if;
 if tg_table_name='pos_menu' then
   update public.pos_stock set dish_id=null where owner_id=old.owner_id and dish_id=old.id;
 end if;
 return new;
end;
$$;
revoke execute on function pos_private.archive_item() from public,anon,authenticated;
create trigger archive_menu before update on public.pos_menu
 for each row execute function pos_private.archive_item();
create trigger archive_stock before update on public.pos_stock
 for each row execute function pos_private.archive_item();

create or replace function public.pos_snapshot() returns jsonb
language sql stable security invoker set search_path = '' as $$
  select jsonb_build_object(
    'menu', coalesce((select jsonb_agg(m order by m.name) from public.pos_menu m where not m.archived), '[]'),
    'orders', coalesce((select jsonb_agg(o order by o.created_at desc)
      from public.pos_orders o where o.closed_at is null or o.closed_at >= now() - interval '8 days'), '[]')
  );
$$;

create or replace function public.pos_floor() returns jsonb language sql stable security invoker set search_path='' as $$
 select public.pos_snapshot() || jsonb_build_object(
 'tax_bps',pos_private.tax_rate(),
 'tables',coalesce((select jsonb_agg(t order by length(t.label),lower(t.label)) from public.pos_tables t where not archived),'[]'),
 'stock',coalesce((select jsonb_agg(s order by lower(s.name)) from public.pos_stock s where not s.archived),'[]'),
 'movements',coalesce((select jsonb_agg(h order by h.id desc) from
  (select * from public.pos_movements order by id desc limit 50) h),'[]'));
$$;
