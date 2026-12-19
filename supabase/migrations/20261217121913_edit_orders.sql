-- Retire holds while keeping the column readable by previous app versions.
update public.pos_tables set reserved=false where reserved and not archived;
revoke update(reserved) on public.pos_tables from authenticated;

create function pos_private.change_order(p_id uuid,p_expected jsonb,p_lines jsonb,p_status text)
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
 update public.pos_orders set lines=items,cents=total where id=p_id and owner_id=actor;
end;
$$;

create function public.pos_change_order(p_id uuid,p_expected jsonb,p_lines jsonb,p_status text)
returns void language sql security invoker set search_path='' as $$
 select pos_private.change_order(p_id,p_expected,p_lines,p_status);
$$;
revoke execute on function pos_private.change_order(uuid,jsonb,jsonb,text),
 public.pos_change_order(uuid,jsonb,jsonb,text) from public,anon;
grant execute on function pos_private.change_order(uuid,jsonb,jsonb,text),
 public.pos_change_order(uuid,jsonb,jsonb,text) to authenticated;