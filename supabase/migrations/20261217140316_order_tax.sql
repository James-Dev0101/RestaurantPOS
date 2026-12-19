alter table public.pos_orders add column tax_bps integer not null default 0 check(tax_bps between 0 and 10000);

-- Store hundredths of one percent. Only expose the caller's own rate.
create function pos_private.tax_rate() returns integer language sql stable security definer set search_path='' as $$
 select coalesce((select case when rate ~ '^[0-9]{1,5}$' then least(rate::integer,10000) end
 from (select raw_user_meta_data->>'tax_bps' as rate from auth.users where id=auth.uid()) settings),0);
$$;
revoke execute on function pos_private.tax_rate() from public,anon;
grant execute on function pos_private.tax_rate() to authenticated;

create function pos_private.with_tax(subtotal bigint, rate integer) returns bigint
language sql immutable strict security invoker set search_path='' as $$
 select subtotal + (subtotal * rate + 5000) / 10000;
$$;
revoke execute on function pos_private.with_tax(bigint,integer) from public,anon,authenticated;

create or replace function public.pos_floor() returns jsonb language sql stable security invoker set search_path='' as $$
 select public.pos_snapshot() || jsonb_build_object(
 'tax_bps',pos_private.tax_rate(),
 'tables',coalesce((select jsonb_agg(t order by length(t.label),lower(t.label)) from public.pos_tables t where not archived),'[]'),
 'stock',coalesce((select jsonb_agg(s order by lower(s.name)) from public.pos_stock s),'[]'),
 'movements',coalesce((select jsonb_agg(h order by h.id desc) from
  (select * from public.pos_movements order by id desc limit 50) h),'[]'));
$$;

create or replace function pos_private.pos_place(p_id uuid, p_destination text, p_lines jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  rate integer := pos_private.tax_rate();
  items jsonb;
  total bigint;
begin
  if actor is null then raise exception 'Login required'; end if;
  if exists(select 1 from public.pos_orders where id=p_id and owner_id=actor) then return; end if;
  if p_lines is null or jsonb_array_length(p_lines) not between 1 and 100 then
    raise exception 'Invalid cart';
  end if;
  if coalesce((p_lines->0->>'tax_bps')::integer,0) <> rate then
    raise exception 'Tax changed';
  end if;
  select jsonb_agg(jsonb_build_object('name', m.name, 'qty', l.qty, 'cents', m.cents) order by m.name),
    sum(m.cents::bigint*l.qty)
    into items, total
    from jsonb_to_recordset(p_lines) as l(id uuid, qty int, cents int, name text)
    join public.pos_menu m on m.id=l.id and m.owner_id=actor and m.available
    where l.qty between 1 and 99 and m.cents=l.cents and m.name=l.name
    having count(distinct m.id) = jsonb_array_length(p_lines);
  if items is null then raise exception 'Menu changed'; end if;
  insert into public.pos_orders(id,owner_id,destination,lines,cents,tax_bps)
    values(p_id,actor,btrim(p_destination),items,pos_private.with_tax(total,rate),rate);
end;
$$;

create or replace function pos_private.change_order(p_id uuid,p_expected jsonb,p_lines jsonb,p_status text)
returns void language plpgsql security definer set search_path='' as $$
declare
 actor uuid := auth.uid();
 original jsonb;
 items jsonb;
 total bigint;
begin
 select lines into original from public.pos_orders
 where id=p_id and owner_id=actor and status='open' for update;
 if not found then raise exception 'Order unavailable'; end if;
 if original is distinct from p_expected then raise exception 'Order changed'; end if;
 if p_status in ('paid','cancelled') then
   perform pos_private.pos_close(p_id,p_status);
   return;
 end if;
 if p_status is distinct from 'open' or p_lines is null or
    jsonb_array_length(p_lines) not between 1 and 100 then
   raise exception 'Invalid cart';
 end if;

 -- Historical prices can only be retained or reduced in quantity.
 select jsonb_agg(jsonb_build_object('name',l.name,'qty',l.qty,'cents',l.cents)
                  order by l.name,l.cents), sum(l.cents::bigint*l.qty)
 into items,total
 from jsonb_to_recordset(p_lines) as l(id uuid,name text,cents int,qty int)
 where l.qty between 1 and 99 and (
   exists(select from public.pos_menu m where m.owner_id=actor and m.available
          and m.id=l.id and m.name=l.name and m.cents=l.cents)
   or exists(select from jsonb_to_recordset(original) as old(name text,cents int,qty int)
             where old.name=l.name and old.cents=l.cents and old.qty>=l.qty)
 )
 having count(distinct (l.name,l.cents))=jsonb_array_length(p_lines);
 if items is null then raise exception 'Menu changed'; end if;
 update public.pos_orders set lines=items,cents=pos_private.with_tax(total,tax_bps) where id=p_id and owner_id=actor;
end;
$$;