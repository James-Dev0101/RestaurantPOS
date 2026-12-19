create table public.pos_stock (
 id uuid primary key default gen_random_uuid(),
 owner_id uuid not null default auth.uid() references auth.users on delete cascade,
 name text not null check(length(btrim(name)) between 1 and 80),
 unit text not null check(length(btrim(unit)) between 1 and 15),
 quantity numeric(15,3) not null,
 minimum numeric(15,3) not null check(minimum>=0),
 cost integer not null check(cost>=0),
 dish_id uuid references public.pos_menu(id),
 per_serving numeric(12,3) not null check(per_serving>0),
 revision bigint not null default 0,
 reason text not null default 'Opening stock'
);
create unique index stock_names on public.pos_stock(owner_id,lower(btrim(name)));
create index stock_dishes on public.pos_stock(dish_id);
create table public.pos_movements (
 id bigint generated always as identity primary key,
 owner_id uuid not null references auth.users on delete cascade,
 stock_id uuid not null references public.pos_stock on delete cascade,
 delta numeric(15,3) not null,
 balance numeric(15,3) not null,
 reason text not null,
 created_at timestamptz not null default now()
);
create index movement_history on public.pos_movements(owner_id,id desc);
create index movement_stock on public.pos_movements(stock_id);
alter table public.pos_stock enable row level security;
alter table public.pos_movements enable row level security;
revoke all on public.pos_stock,public.pos_movements from public,anon,authenticated;
grant select on public.pos_stock,public.pos_movements to authenticated;
grant insert(name,unit,quantity,minimum,cost,dish_id,per_serving),
 update(name,quantity,minimum,cost,dish_id,per_serving,reason) on public.pos_stock to authenticated;
create policy own_stock on public.pos_stock for all to authenticated
 using(owner_id=(select auth.uid())) with check(owner_id=(select auth.uid()));
create policy own_history on public.pos_movements for select to authenticated
 using(owner_id=(select auth.uid()));

create function pos_private.record_stock() returns trigger language plpgsql security definer set search_path='' as $$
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
   insert into public.pos_movements(owner_id,stock_id,delta,balance,reason)
   values(new.owner_id,new.id,new.quantity-coalesce(old.quantity,0),new.quantity,new.reason);
 end if;
 return new;
end;
$$;
create trigger stock_validate before insert or update on public.pos_stock
 for each row execute function pos_private.record_stock();
create trigger stock_log after insert or update on public.pos_stock
 for each row execute function pos_private.record_stock();

-- Deduct the final ticket once, even if physical counts need reconciliation.
create function pos_private.consume_stock() returns trigger language plpgsql security invoker set search_path='' as $$
begin
 update public.pos_stock s set quantity=s.quantity-s.per_serving*used.qty,reason='Sale #'||new.ticket
 from (select m.id,sum(l.qty) qty from jsonb_to_recordset(new.lines) l(name text,qty int)
       join public.pos_menu m on m.name=l.name and m.owner_id=new.owner_id group by m.id) used
 where s.owner_id=new.owner_id and s.dish_id=used.id;
 return new;
end;
$$;
create trigger stock_sale after update of status on public.pos_orders
 for each row when(old.status='open' and new.status='paid') execute function pos_private.consume_stock();
revoke execute on function pos_private.record_stock(),pos_private.consume_stock() from public,anon,authenticated;

create or replace function public.pos_floor() returns jsonb language sql stable security invoker set search_path='' as $$
 select public.pos_snapshot() || jsonb_build_object(
 'tables',coalesce((select jsonb_agg(t order by length(t.label),lower(t.label)) from public.pos_tables t where not archived),'[]'),
 'stock',coalesce((select jsonb_agg(s order by lower(s.name)) from public.pos_stock s),'[]'),
 'movements',coalesce((select jsonb_agg(h order by h.id desc) from
  (select * from public.pos_movements order by id desc limit 50) h),'[]'));
$$;
alter publication supabase_realtime add table public.pos_stock;