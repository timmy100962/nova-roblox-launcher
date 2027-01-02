-- The public server someone is in, so people in Nova Chat can join them. Nova refreshes it while they play.
create table nova_private.playing (uid text primary key references nova_private.users(id) on delete cascade,
 place text not null check(place ~ '^[1-9][0-9]{0,19}$'), server uuid not null, game text not null check(char_length(game) between 1 and 80), seen timestamptz not null default now());
alter table nova_private.playing enable row level security;
-- Without a place it takes your server away.
create function public.nova_playing(p_actor text,p_place text,p_server text,p_game text)
returns jsonb language plpgsql security definer set search_path=pg_catalog,nova_private as $$
begin
 delete from nova_private.playing where seen<now()-interval '1 day' or (uid=p_actor and p_place is null);
 if p_place is not null then
  insert into nova_private.playing(uid,place,server,game) values(p_actor,p_place,p_server::uuid,p_game)
   on conflict(uid) do update set place=excluded.place,server=excluded.server,game=excluded.game,seen=now();
 end if;
 return '{"ok":true}';
end $$;
revoke all on function public.nova_playing(text,text,text,text) from public,anon,authenticated;
grant execute on function public.nova_playing(text,text,text,text) to service_role;
-- The same as before, plus what people are playing. They come first. Blocked people still don't see each other.
create or replace function public.nova_people(p_actor text,p_name text)
returns jsonb language plpgsql security definer set search_path=pg_catalog,nova_private as $$
begin
 update nova_private.users set seen=now() where id=p_actor;
 return jsonb_build_object('people',(select coalesce(jsonb_agg(nova_private.person(q.id)||jsonb_build_object('playing',
   case when q.place is null then null else jsonb_build_object('place',q.place,'server',q.server,'game',q.game) end) order by q.place is null,q.seen desc),'[]') from
  (select u.id,u.seen,p.place,p.server,p.game from nova_private.users u left join nova_private.playing p on p.uid=u.id and p.seen>now()-interval '5 minutes'
    where u.id<>p_actor and u.seen>now()-interval '14 days' and not nova_private.blocked(p_actor,u.id)
    and (p_name is null or starts_with(lower(u.username),lower(p_name))) order by p.place is null,u.seen desc limit 50) q));
end $$;
