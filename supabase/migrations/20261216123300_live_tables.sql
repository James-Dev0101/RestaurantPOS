create table public.pos_tables (
 id uuid primary key default gen_random_uuid(),
 owner_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
 label text not null check (length(btrim(label)) between 1 and 30),
 seats int not null check (seats between 1 and 99),
 reserved boolean not null default false,
 archived boolean not null default false,
 revision int not null default 0
);
create unique index pos_table_names on public.pos_tables(owner_id,lower(btrim(label))) where not archived;
create index pos_table_owner on public.pos_tables(owner_id);
alter table public.pos_tables enable row level security;
create policy own_tables on public.pos_tables for all to authenticated
 using (owner_id=(select auth.uid())) with check(owner_id=(select auth.uid()));
revoke all on public.pos_tables from public,anon,authenticated;
grant select,insert(label,seats),update(label,seats,reserved,archived) on public.pos_tables to authenticated;

alter table public.pos_orders add column table_id uuid references public.pos_tables(id) on delete set null;
create index pos_order_table on public.pos_orders(table_id);
create unique index pos_one_open_per_table on public.pos_orders(table_id) where status='open' and table_id is not null;

create function pos_private.guard_table() returns trigger language plpgsql security invoker set search_path='' as $$
begin
 if old.archived or exists(select 1 from public.pos_orders where table_id=old.id and status='open') then
  raise exception 'Table unavailable';
 end if;
 new.revision := old.revision + 1;
 return new;
end;
$$;
create trigger pos_guard before update on public.pos_tables for each row execute function pos_private.guard_table();

-- Lock the selected table until the order commits. Reject stale carts and reservations.
create function pos_private.seat_order(p_id uuid,p_table uuid,p_revision int,p_lines jsonb)
returns void language plpgsql security definer set search_path='' as $$
declare
 actor uuid := auth.uid();
 desk public.pos_tables%rowtype;
begin
 if actor is null then raise exception 'Login required'; end if;
 select * into desk from public.pos_tables where id=p_table and owner_id=actor for update;
 if not found then raise exception 'Table unavailable'; end if;
 if exists(select 1 from public.pos_orders where owner_id=actor and id=p_id and table_id=p_table) then return; end if;
 if desk.archived or desk.reserved or desk.revision is distinct from p_revision or
    exists(select 1 from public.pos_orders where table_id=p_table and status='open') or
    exists(select 1 from public.pos_orders where id=p_id) then
  raise exception 'Table unavailable';
 end if;
 perform pos_private.pos_place(p_id,'Table '||desk.label,p_lines);
 update public.pos_orders set table_id=p_table where id=p_id and owner_id=actor;
end;
$$;
create function public.pos_seat_order(p_id uuid,p_table uuid,p_revision int,p_lines jsonb)
returns void language sql security invoker set search_path='' as $$
 select pos_private.seat_order(p_id,p_table,p_revision,p_lines);
$$;
revoke execute on function pos_private.seat_order(uuid,uuid,int,jsonb),public.pos_seat_order(uuid,uuid,int,jsonb) from public,anon;
grant execute on function pos_private.seat_order(uuid,uuid,int,jsonb),public.pos_seat_order(uuid,uuid,int,jsonb) to authenticated;

create function public.pos_floor() returns jsonb language sql stable security invoker set search_path='' as $$
 select public.pos_snapshot() || jsonb_build_object('tables',
   coalesce((select jsonb_agg(t order by length(t.label),lower(t.label)) from public.pos_tables t where not archived),'[]'::jsonb));
$$;
revoke execute on function public.pos_floor() from public,anon;
grant execute on function public.pos_floor() to authenticated;
alter publication supabase_realtime add table public.pos_tables,public.pos_orders,public.pos_menu;
