create function public.pos_menu_from_stock(
 p_stock uuid, p_revision bigint, p_name text, p_cents integer, p_category text, p_photo text
) returns void language plpgsql security invoker set search_path='' as $$
declare new_dish uuid;
begin
 insert into public.pos_menu(name,cents,category,photo_path)
 values (p_name,p_cents,p_category,p_photo) returning id into new_dish;

 update public.pos_stock set dish_id=new_dish, per_serving=1
 where id=p_stock and owner_id=(select auth.uid())
 and revision=p_revision and dish_id is null;
 if not found then raise exception 'Stock unavailable'; end if;
end;
$$;
revoke execute on function public.pos_menu_from_stock(uuid,bigint,text,integer,text,text) from public,anon;
grant execute on function public.pos_menu_from_stock(uuid,bigint,text,integer,text,text) to authenticated;
