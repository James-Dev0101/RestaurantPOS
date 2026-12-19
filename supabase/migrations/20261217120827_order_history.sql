create index pos_orders_by_date on public.pos_orders(owner_id,created_at desc,ticket desc);

create function public.pos_order_history(
 p_month timestamptz, p_next timestamptz, p_start timestamptz, p_end timestamptz,
 p_status text, p_search text, p_page integer
) returns jsonb language sql stable security invoker set search_path='' as $$
 with totals as (
   select count(*) as orders, coalesce(sum(cents),0) as amount,
     coalesce(sum(cents) filter(where status='cancelled'),0) as cancelled,
     coalesce(sum(cents) filter(where status='open'),0) as unpaid
   from public.pos_orders where owner_id=(select auth.uid())
     and created_at>=p_month and created_at<p_next
 ), sales as (
   select coalesce(sum(cents),0) as paid from public.pos_orders
   where owner_id=(select auth.uid()) and status='paid' and closed_at>=p_month and closed_at<p_next
 ), matches as (
   select o.* from public.pos_orders o
   where owner_id=(select auth.uid())
     and created_at>=p_start and created_at<p_end
     and (p_status='' or status=p_status)
     and (p_search='' or strpos(lower('#'||ticket::text||' '||destination),lower(p_search))>0
       or exists(select 1 from jsonb_array_elements(lines) item where strpos(lower(item->>'name'),lower(p_search))>0))
 ), page_rows as (
   select * from matches order by created_at desc,ticket desc
   limit 25 offset greatest(p_page,0)::bigint*25
 )
 select to_jsonb(totals)||to_jsonb(sales)||jsonb_build_object(
   'count',(select count(*) from matches),
   'subtotal',(select coalesce(sum(cents),0) from matches),
   'tickets',coalesce((select jsonb_agg(p order by p.created_at desc,p.ticket desc) from page_rows p),'[]'::jsonb)
 ) from totals,sales;
$$;
revoke execute on function public.pos_order_history(timestamptz,timestamptz,timestamptz,timestamptz,text,text,integer) from public,anon;
grant execute on function public.pos_order_history(timestamptz,timestamptz,timestamptz,timestamptz,text,text,integer) to authenticated;