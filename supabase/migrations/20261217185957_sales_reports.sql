-- Boundaries are local hours, days or months converted to UTC by the device.
create function public.pos_reports(p_bounds timestamptz[], p_first date, p_until date)
returns jsonb language sql stable security invoker set search_path='' as $$
  with closed as (
    select status,cents,lines,closed_at,
      case when destination='Takeaway' then 'Takeaway' else 'Dine in' end as channel
    from public.pos_orders
    where owner_id=(select auth.uid())
      and closed_at>=p_bounds[1] and closed_at<p_bounds[cardinality(p_bounds)]
  ), paid as (
    select * from closed where status='paid'
  ), dishes as (
    select l.name, sum(l.qty) as units, sum(l.qty::bigint*l.cents) as amount
    from paid cross join lateral jsonb_to_recordset(lines) l(name text,qty int,cents int)
    group by l.name
  ), trend as (
    select width_bucket(closed_at,p_bounds)-1 as slot, count(*) as orders,sum(cents) as amount
    from paid group by 1
  ), channels as (
    select channel as name,count(*) as orders,sum(cents) as amount from paid group by channel
  ), expenses as (
    select category as name,sum(amount) as amount from public.pos_expenses
    where owner_id=(select auth.uid()) and not voided and spent_on>=p_first and spent_on<p_until
    group by category
  )
  select jsonb_build_object(
    'trend',coalesce((select jsonb_agg(t order by slot) from trend t),'[]'),
    'dishes',coalesce((select jsonb_agg(d order by units desc,name) from dishes d),'[]'),
    'channels',coalesce((select jsonb_agg(c order by amount desc) from channels c),'[]'),
    'expenses',coalesce((select jsonb_agg(e order by amount desc) from expenses e),'[]'),
    'cancelled',(select count(*) from closed where status='cancelled')
  );
$$;
revoke execute on function public.pos_reports(timestamptz[],date,date) from public,anon;
grant execute on function public.pos_reports(timestamptz[],date,date) to authenticated;
