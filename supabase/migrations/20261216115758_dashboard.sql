begin;

create table public.pos_menu (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  name text not null check (char_length(btrim(name)) between 1 and 80),
  cents integer not null check (cents between 1 and 99999999),
  available boolean not null default true
);
create unique index pos_menu_names on public.pos_menu(owner_id, lower(btrim(name)));

create table public.pos_orders (
  id uuid primary key,
  owner_id uuid not null references auth.users(id) on delete cascade,
  ticket bigint generated always as identity,
  destination text not null check (char_length(destination) between 1 and 40),
  lines jsonb not null,
  cents bigint not null check (cents > 0),
  status text not null default 'open' check (status in ('open','paid','cancelled')),
  created_at timestamptz not null default now(),
  closed_at timestamptz
);
create index pos_order_history on public.pos_orders(owner_id, closed_at);
alter table public.pos_menu enable row level security;
alter table public.pos_orders enable row level security;
create policy own_menu on public.pos_menu for all to authenticated
  using (owner_id = (select auth.uid())) with check (owner_id = (select auth.uid()));
create policy own_orders on public.pos_orders for select to authenticated
  using (owner_id = (select auth.uid()));

revoke all on public.pos_menu, public.pos_orders from public, anon, authenticated;
grant select, insert(name,cents), update(name,cents,available) on public.pos_menu to authenticated;
grant select on public.pos_orders to authenticated;

-- Return all open tickets and enough closed history for seven local calendar days.
create function public.pos_snapshot() returns jsonb
language sql stable security invoker set search_path = '' as $$
  select jsonb_build_object(
    'menu', coalesce((select jsonb_agg(m order by m.name) from public.pos_menu m), '[]'),
    'orders', coalesce((select jsonb_agg(o order by o.created_at desc)
      from public.pos_orders o where o.closed_at is null or o.closed_at >= now() - interval '8 days'), '[]')
  );
$$;

create schema pos_private;
revoke all on schema pos_private from public, anon;
grant usage on schema pos_private to authenticated;

-- Snapshot names and prices, rejecting changes since the cart was drawn.
create function pos_private.pos_place(p_id uuid, p_destination text, p_lines jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  items jsonb;
  total bigint;
begin
  if actor is null then raise exception 'Login required'; end if;
  if exists(select 1 from public.pos_orders where id=p_id and owner_id=actor) then return; end if;
  if p_lines is null or jsonb_array_length(p_lines) not between 1 and 100 then
    raise exception 'Invalid cart';
  end if;
  select jsonb_agg(jsonb_build_object('name', m.name, 'qty', l.qty, 'cents', m.cents) order by m.name),
    sum(m.cents::bigint*l.qty)
    into items, total
    from jsonb_to_recordset(p_lines) as l(id uuid, qty int, cents int, name text)
    join public.pos_menu m on m.id=l.id and m.owner_id=actor and m.available
    where l.qty between 1 and 99 and m.cents=l.cents and m.name=l.name
    having count(distinct m.id) = jsonb_array_length(p_lines);
  if items is null then raise exception 'Menu changed'; end if;
  insert into public.pos_orders(id,owner_id,destination,lines,cents)
    values(p_id,actor,btrim(p_destination),items,total);
end;
$$;

create function pos_private.pos_close(p_id uuid, p_status text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if p_status not in ('paid','cancelled') then raise exception 'Invalid status'; end if;
  update public.pos_orders set status=p_status, closed_at=now()
    where owner_id=auth.uid() and id=p_id and status='open';
  if not found then raise exception 'Order unavailable'; end if;
end;
$$;
revoke execute on function pos_private.pos_place(uuid,text,jsonb), pos_private.pos_close(uuid,text) from public, anon;
grant execute on function pos_private.pos_place(uuid,text,jsonb), pos_private.pos_close(uuid,text) to authenticated;

create function public.pos_place(p_id uuid, p_destination text, p_lines jsonb)
returns void language sql security invoker set search_path = '' as $$
  select pos_private.pos_place(p_id, p_destination, p_lines);
$$;
create function public.pos_close(p_id uuid, p_status text)
returns void language sql security invoker set search_path = '' as $$
  select pos_private.pos_close(p_id, p_status);
$$;
revoke execute on function public.pos_snapshot(), public.pos_place(uuid,text,jsonb), public.pos_close(uuid,text) from public, anon;
grant execute on function public.pos_snapshot(), public.pos_place(uuid,text,jsonb), public.pos_close(uuid,text) to authenticated;
commit;

