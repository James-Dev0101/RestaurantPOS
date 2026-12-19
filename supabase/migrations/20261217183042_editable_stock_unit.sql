alter table public.pos_movements add column unit text;
update public.pos_movements m set unit=s.unit
from public.pos_stock s where s.id=m.stock_id and s.owner_id=m.owner_id;
alter table public.pos_movements alter column unit set not null;
grant update(unit) on public.pos_stock to authenticated;

create or replace function pos_private.record_stock() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is distinct from new.owner_id or
   (new.dish_id is not null and not exists(select from public.pos_menu where owner_id=new.owner_id and id=new.dish_id))
 then raise exception 'Invalid stock item'; end if;
 if tg_when='BEFORE' then
   if tg_op='UPDATE' then new.revision:=old.revision+1; end if;
   if pg_trigger_depth()=1 and tg_op='UPDATE' and new.quantity<>old.quantity and
      new.reason not in ('Restock','Usage','Waste','Stock count') then raise exception 'Invalid movement'; end if;
   if new.quantity<0 and pg_trigger_depth()=1 and
     (tg_op='INSERT' or new.quantity<old.quantity) then raise exception 'Insufficient stock'; end if;
   return new;
 end if;
 if tg_op='INSERT' or new.quantity<>old.quantity then
   insert into public.pos_movements(owner_id,stock_id,delta,balance,reason,unit)
   values(new.owner_id,new.id,new.quantity-coalesce(old.quantity,0),new.quantity,new.reason,new.unit);
 end if;
 return new;
end;
$$;
