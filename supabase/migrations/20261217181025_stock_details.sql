alter table public.pos_stock
  add column category text check (length(category) <= 60),
  add column supplier text check (length(supplier) <= 120),
  add column storage_location text check (length(storage_location) <= 80);

grant insert(category, supplier, storage_location),
      update(category, supplier, storage_location)
on public.pos_stock to authenticated;
