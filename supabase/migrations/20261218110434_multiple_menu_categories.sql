-- Allow serialized category lists while retaining existing plain-text categories.
alter table public.pos_menu drop constraint pos_menu_category_check;
alter table public.pos_menu add constraint pos_menu_category_check
  check(length(btrim(category)) between 1 and 4096);
