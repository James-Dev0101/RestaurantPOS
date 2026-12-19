create table public.pos_expenses (
  id uuid primary key,
  owner_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  spent_on date not null,
  category text not null check (length(btrim(category)) between 1 and 60),
  description text not null check (length(btrim(description)) between 1 and 160),
  amount bigint not null check (amount between 1 and 999999999999),
  created_at timestamptz not null default now(),
  revision integer not null default 0,
  voided boolean not null default false
);
create index pos_expenses_period on public.pos_expenses(owner_id,spent_on desc,created_at desc);
alter table public.pos_expenses enable row level security;
revoke all on public.pos_expenses from public, anon, authenticated;
grant select, insert(id,spent_on,category,description,amount),
  update(spent_on,category,description,amount,voided) on public.pos_expenses to authenticated;
create policy own_expenses on public.pos_expenses for all to authenticated
  using(owner_id=(select auth.uid())) with check(owner_id=(select auth.uid()));

create function pos_private.expense_revision() returns trigger
language plpgsql security invoker set search_path='' as $$
begin
  if old.voided then raise exception 'Expense already voided'; end if;
  new.revision := old.revision+1;
  return new;
end;
$$;
revoke execute on function pos_private.expense_revision() from public,anon,authenticated;
create trigger expense_revision before update on public.pos_expenses
  for each row execute function pos_private.expense_revision();

-- Payment timestamps use local calendar boundaries supplied as UTC instants.
-- Expenses use the restaurant's entered calendar dates.
create function public.pos_finance(p_start timestamptz,p_end timestamptz,p_first date,p_until date)
returns jsonb language sql stable security invoker set search_path='' as $$
  with receipts as (
    select o.cents, (select sum(l.qty::bigint*l.cents)
      from jsonb_to_recordset(o.lines) as l(qty int,cents int)) as subtotal
    from public.pos_orders o
    where o.owner_id=(select auth.uid()) and o.status='paid'
      and o.closed_at>=p_start and o.closed_at<p_end
  )
  select jsonb_build_object(
    'paid',coalesce(sum(cents),0),
    'tax',coalesce(sum(cents-subtotal),0),
    'count',count(*),
    'expenses',coalesce((select jsonb_agg(e order by spent_on desc,created_at desc,id)
      from public.pos_expenses e where e.owner_id=(select auth.uid())
      and not e.voided and spent_on>=p_first and spent_on<p_until),'[]'::jsonb)
  ) from receipts;
$$;
revoke execute on function public.pos_finance(timestamptz,timestamptz,date,date) from public,anon;
grant execute on function public.pos_finance(timestamptz,timestamptz,date,date) to authenticated;
alter publication supabase_realtime add table public.pos_expenses;
