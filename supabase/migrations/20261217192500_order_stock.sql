-- Replace payment-time deduction with order-time deduction.
alter table public.pos_orders add column stock_on_order boolean not null default false;
alter table public.pos_orders alter column stock_on_order set default true;
drop trigger stock_sale on public.pos_orders;
create or replace function pos_private.consume_stock() returns trigger language plpgsql security invoker set search_path='' as $$
declare previous jsonb := '[]'; current_lines jsonb := '[]';
begin
 if not new.stock_on_order then
   if tg_op<>'UPDATE' then return new; end if;
   if old.status<>'open' or new.status<>'paid' then return new; end if;
   current_lines:=new.lines;
 else
 if tg_op='UPDATE' and old.status in ('open','paid') then previous:=old.lines; end if;
 if new.status in ('open','paid') then current_lines:=new.lines; end if;
 end if;
 update public.pos_stock s set quantity=s.quantity-s.per_serving*used.qty,reason='Order #'||new.ticket
 from (
   select m.id,sum(l.qty) qty from (
     select name,qty from jsonb_to_recordset(current_lines) as n(name text,qty int)
     union all select name,-qty from jsonb_to_recordset(previous) as o(name text,qty int)
   ) l join public.pos_menu m on m.name=l.name and m.owner_id=new.owner_id and not m.archived
   group by m.id having sum(l.qty)<>0
 ) used
 where s.owner_id=new.owner_id and s.dish_id=used.id and not s.archived;
 return new;
end;
$$;
create trigger stock_sale after insert or update of lines,status on public.pos_orders
 for each row execute function pos_private.consume_stock();

