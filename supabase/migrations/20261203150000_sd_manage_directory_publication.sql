alter table public.sd_listings add column withdrawn_at timestamptz;
create function public.sd_manage_search(p_term text, p_withdrawn boolean, p_after bigint default 0)
returns table(id bigint,name_ar text,name_en text,state_ar text,locality_ar text,address_ar text,updated_at timestamptz)
language plpgsql stable security definer set search_path='' as $$
begin
 if not exists(select 1 from public.sd_directory_admins where user_id=auth.uid()) then raise insufficient_privilege; end if;
 return query select l.id,l.name_ar,l.name_en,l.state_ar,coalesce(l.locality_ar,l.city_ar),l.address_ar,l.updated_at
 from public.sd_listings l where l.id>p_after and
 ((not p_withdrawn and l.publication_status='published') or (p_withdrawn and l.publication_status='draft' and l.withdrawn_at is not null))
 and strpos(lower(concat_ws(' ',l.name_ar,l.name_en,l.state_ar,l.locality_ar,l.city_ar,l.address_ar)),lower(trim(coalesce(p_term,''))))>0
 order by l.id limit 31;
end $$;
create function public.sd_manage_listing(p_id bigint,p_action text,p_expected timestamptz,p_withdrawn boolean)
returns void language plpgsql security definer set search_path='' as $$
declare l public.sd_listings%rowtype;
begin
 if not exists(select 1 from public.sd_directory_admins where user_id=auth.uid()) then raise insufficient_privilege; end if;
 select * into l from public.sd_listings where id=p_id for update;
 if not found or l.updated_at is distinct from p_expected or
 not ((p_withdrawn is false and l.publication_status='published') or (p_withdrawn is true and l.publication_status='draft' and l.withdrawn_at is not null)) then raise exception 'Listing changed'; end if;
 if p_action='withdraw' and not p_withdrawn then
 update public.sd_listings set publication_status='draft',withdrawn_at=now(),updated_at=clock_timestamp() where id=p_id;
 elsif p_action='restore' and p_withdrawn then
 update public.sd_listings set publication_status='published',withdrawn_at=null,updated_at=clock_timestamp() where id=p_id;
 elsif p_action='delete' then
 update public.sd_listing_suggestions set status='rejected',reviewed_at=now(),reviewed_by=auth.uid(),review_note='حُذفت المنشأة بقرار الإدارة' where listing_id=p_id and status='pending';
 delete from public.sd_listings where id=p_id;
 else raise exception 'Invalid action'; end if;
end $$;
revoke all on function public.sd_manage_search(text,boolean,bigint),public.sd_manage_listing(bigint,text,timestamptz,boolean) from public,anon;
grant execute on function public.sd_manage_search(text,boolean,bigint),public.sd_manage_listing(bigint,text,timestamptz,boolean) to authenticated;