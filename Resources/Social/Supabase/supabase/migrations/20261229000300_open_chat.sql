-- Anyone can join by typing a Roblox username, so a name is only a label and is never proof of who someone is.
-- Every sign-in gets its own account with a random id. Typing someone else's name never opens their chats.
alter table nova_private.users add column roblox text, add column seen timestamptz not null default now();
update nova_private.users set roblox=id;
alter table nova_private.users alter column roblox set not null;
create index on nova_private.users(seen desc);
create or replace function nova_private.person(x text) returns jsonb language sql stable as $$
select jsonb_build_object('id',u.id,'username',u.username,'display',u.display,'roblox',u.roblox,'online',u.seen>now()-interval '3 minutes','voice',a.voice)
from nova_private.users u join nova_private.approved a using(id) where u.id=x $$;
-- Chats no longer need an accepted friend request. This decides who may message or call whom.
create or replace function nova_private.friend(x text,y text) returns boolean language sql stable as $$
select x<>y and not nova_private.blocked(x,y) and exists(select 1 from nova_private.users where id=y) $$;
create or replace function public.nova_signin(p_data jsonb)
returns jsonb language plpgsql security definer set search_path=pg_catalog,nova_private as $$
declare t text:=p_data->>'id';
begin
 insert into nova_private.approved(id) values(t);
 insert into nova_private.users(id,username,display,roblox) values(t,p_data->>'username',p_data->>'display',p_data->>'roblox');
 insert into nova_private.sessions values(p_data->>'tokenHash',t,now()+interval '60 days');
 return '{}';
end $$;
-- Who else is here, newest first. Asking also marks you as online.
create function public.nova_people(p_actor text,p_name text)
returns jsonb language plpgsql security definer set search_path=pg_catalog,nova_private as $$
begin
 update nova_private.users set seen=now() where id=p_actor;
 return jsonb_build_object('people',(select coalesce(jsonb_agg(nova_private.person(q.id) order by q.seen desc),'[]') from
  (select id,seen from nova_private.users where id<>p_actor and seen>now()-interval '14 days' and not nova_private.blocked(p_actor,id)
    and (p_name is null or starts_with(lower(username),lower(p_name))) order by seen desc limit 50) q));
end $$;
revoke all on function public.nova_people(text,text) from public,anon,authenticated;
grant execute on function public.nova_people(text,text) to service_role;
-- An account lasts as long as its sign-in. Signing out, or 60 days away, deletes it and its messages.
create function nova_private.forget() returns trigger language plpgsql security definer set search_path=pg_catalog,nova_private as $$
begin
 if exists(select 1 from nova_private.sessions where uid=old.uid) then return null; end if;
 delete from nova_private.rooms where kind='dm' and id in (select room from nova_private.members where uid=old.uid);
 delete from nova_private.messages where sender=old.uid;
 delete from nova_private.calls where a=old.uid or b=old.uid;
 delete from nova_private.invites where sender=old.uid or receiver=old.uid;
 delete from nova_private.approved where id=old.uid;
 return null;
end $$;
create trigger forget after delete on nova_private.sessions for each row execute function nova_private.forget();
-- Someone can leave right after being reported, so a report keeps who it was about and what they said.
alter table nova_private.reports add column evidence jsonb;
create function nova_private.keep_evidence() returns trigger language plpgsql security definer set search_path=pg_catalog,nova_private as $$
begin
 new.evidence:=jsonb_build_object('target',nova_private.person(new.target),'messages',(select coalesce(jsonb_agg(q.body order by q.created),'[]') from
  (select body,created from nova_private.messages where sender=new.target and room in (select room from nova_private.members where uid=new.reporter)
    order by created desc limit 20) q));
 return new;
end $$;
create trigger keep_evidence before insert on nova_private.reports for each row execute function nova_private.keep_evidence();
