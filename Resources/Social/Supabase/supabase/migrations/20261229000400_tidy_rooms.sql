-- A private chat goes when either person leaves it, for example by blocking. A group goes with its last person.
create function nova_private.tidy_room() returns trigger language plpgsql security definer set search_path=pg_catalog,nova_private as $$
begin
 delete from nova_private.rooms where id=old.room
  and (kind='dm' or not exists(select 1 from nova_private.members where room=old.room and status='joined'));
 return null;
end $$;
create trigger tidy_room after delete on nova_private.members for each row execute function nova_private.tidy_room();
delete from nova_private.rooms r where not exists(select 1 from nova_private.members where room=r.id and status='joined');
