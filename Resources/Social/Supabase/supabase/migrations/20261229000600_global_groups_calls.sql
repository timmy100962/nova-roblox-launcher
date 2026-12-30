-- Global chat, groups you can leave, and calls inside any private chat or group.
create function nova_private.global_room() returns uuid language sql immutable as $$ select '00000000-0000-4000-8000-000000000001'::uuid $$;
-- It has no members: everyone who is signed in can read and write in it.
insert into nova_private.rooms(id,kind,name,owner) values(nova_private.global_room(),'global','Global chat','');
create or replace function nova_private.room_ok(r uuid,x text) returns boolean language sql stable as $$
select r=nova_private.global_room() or (exists(select 1 from nova_private.members where room=r and uid=x and status='joined')
and not exists(select 1 from nova_private.members where room=r and status='joined' and nova_private.blocked(x,uid))) $$;
create function nova_private.last_message(r uuid,x text) returns text language sql stable as $$
select coalesce((select id::text from nova_private.messages where room=r and not nova_private.blocked(x,sender) order by created desc,id desc limit 1),'') $$;
create function nova_private.room_messages(r uuid,x text) returns jsonb language sql stable as $$
with q as (select * from nova_private.messages where room=r and not nova_private.blocked(x,sender) order by created desc,id desc limit 80)
select jsonb_build_object('room',r,'last',nova_private.last_message(r,x),
 'messages',(select coalesce(jsonb_agg(to_jsonb(q) order by q.created,q.id),'[]') from q),
 'people',(select coalesce(jsonb_agg(nova_private.person(s.sender)),'[]') from (select distinct sender from q) s)) $$;
create or replace function nova_private.keep_evidence() returns trigger language plpgsql security definer set search_path=pg_catalog,nova_private as $$
begin
 new.evidence:=jsonb_build_object('target',nova_private.person(new.target),'messages',(select coalesce(jsonb_agg(q.body order by q.created),'[]') from
  (select body,created from nova_private.messages where sender=new.target
    and (room=nova_private.global_room() or room in (select room from nova_private.members where uid=new.reporter))
    order by created desc limit 20) q));
 return new;
end $$;

-- Who is in the call of a chat. Leaving the chat, or signing out, leaves its call too.
create table nova_private.call_people (room uuid not null, uid text not null unique, joined timestamptz not null default clock_timestamp(), seen timestamptz not null default now(),
 primary key(room,uid), foreign key(room,uid) references nova_private.members(room,uid) on delete cascade);
alter table nova_private.call_people enable row level security;
create or replace function nova_private.forget() returns trigger language plpgsql security definer set search_path=pg_catalog,nova_private as $$
begin
 if exists(select 1 from nova_private.sessions where uid=old.uid) then return null; end if;
 delete from nova_private.rooms where kind='dm' and id in (select room from nova_private.members where uid=old.uid);
 delete from nova_private.messages where sender=old.uid;
 delete from nova_private.invites where sender=old.uid or receiver=old.uid;
 delete from nova_private.approved where id=old.uid;
 return null;
end $$;

-- The same as before without the old two-person calls and invite codes, plus the new actions.
create or replace function public.nova_social(p_action text, p_actor text, p_data jsonb)
returns jsonb language plpgsql security definer set search_path=pg_catalog,nova_private as $$
declare
 x text:=p_actor; d jsonb:=coalesce(p_data,'{}'::jsonb); t text:=d->>'id';
 r uuid:=nullif(d->>'room','')::uuid; z uuid; v jsonb; result jsonb; n integer; since bigint; seen_to bigint; k text;
begin
 if p_action='rate' then
   insert into nova_private.rates(key,started,n) values(x,now(),1)
   on conflict(key) do update set
    n=case when nova_private.rates.started < now()-make_interval(secs=>(d->>'seconds')::integer) then 1 else nova_private.rates.n+1 end,
    started=case when nova_private.rates.started < now()-make_interval(secs=>(d->>'seconds')::integer) then now() else nova_private.rates.started end
   returning nova_private.rates.n into n;
   if n>(d->>'max')::integer then perform nova_private.fail(429,'Please wait before trying again.'); end if;
   return '{}';
 end if;
 if p_action='auth' then
   select s.uid into t from nova_private.sessions s join nova_private.approved a on a.id=s.uid where s.hash=x and s.expires>now();
   if t is null then perform nova_private.fail(401,'Your session expired or access was removed.'); end if;
   update nova_private.sessions set expires=now()+interval '60 days' where hash=x and expires<now()+interval '59 days';
   return jsonb_build_object('id',t);
 end if;
 if x is null or not exists(select 1 from nova_private.users where id=x) then perform nova_private.fail(401,'Sign in to Nova Social.'); end if;
 if p_action='me' then return nova_private.person(x); end if;
 if p_action='logout' then delete from nova_private.sessions where hash=d->>'tokenHash' and uid=x; return '{"ok":true}'; end if;
 if p_action in ('friend/request','friend/respond','friend/remove','block','unblock','report','invite/request') then
   if t is null or t=x or not exists(select 1 from nova_private.users where id=t) then perform nova_private.fail(404,'Account unavailable.'); end if;
 end if;
 if p_action='friend/request' then
   if nova_private.blocked(x,t) then perform nova_private.fail(403,'Account unavailable.'); end if;
   if exists(select 1 from nova_private.relations where (a=x and b=t) or (a=t and b=x)) then perform nova_private.fail(409,'A friendship or request already exists.'); end if;
   insert into nova_private.relations values(x,t,'pending'); return '{"ok":true}';
 elsif p_action='friend/respond' then
   if d->>'accept'='true' and not nova_private.blocked(x,t) then
    update nova_private.relations set status='accepted' where a=t and b=x and status='pending';
   else delete from nova_private.relations where a=t and b=x and status='pending'; end if;
   return '{"ok":true}';
 elsif p_action in ('friend/remove','block') then
   if p_action='block' then
    insert into nova_private.blocks values(x,t) on conflict do nothing;
    delete from nova_private.call_people where uid=x and room in (select room from nova_private.call_people where uid=t);
   end if;
   delete from nova_private.relations where (a=x and b=t) or (a=t and b=x);
   delete from nova_private.members where room in (select id from nova_private.rooms where kind='dm') and uid in (x,t)
    and room in (select room from nova_private.members where uid=x intersect select room from nova_private.members where uid=t);
   return '{"ok":true}';
 elsif p_action='unblock' then delete from nova_private.blocks where a=x and b=t; return '{"ok":true}';
 elsif p_action='report' then
   insert into nova_private.reports(reporter,target,reason) values(x,t,d->>'reason'); return '{"ok":true}';
 elsif p_action='invite/request' then
   if nova_private.blocked(x,t) then perform nova_private.fail(403,'Account unavailable.'); end if;
   if exists(select 1 from nova_private.invites where sender=x and receiver=t and created>now()-interval '1 hour') then perform nova_private.fail(429,'An invite was already sent recently.'); end if;
   insert into nova_private.invites(sender,receiver,link) values(x,t,d->>'link'); return '{"ok":true}';
 elsif p_action='invite/respond' then
   delete from nova_private.invites where id=(d->>'id')::uuid and receiver=x and created>now()-interval '1 day'
    returning case when d->>'accept'='true' and not nova_private.blocked(x,sender) then link else null end into k;
   return jsonb_build_object('link',k);
 end if;
 if p_action='room/create' then
   if jsonb_typeof(d->'ids') is distinct from 'array' then perform nova_private.fail(400,'Choose friends.'); end if;
   n:=jsonb_array_length(d->'ids'); k:=case when d->>'kind'='group' then 'group' else 'dm' end;
   if n<1 or n>9 or (k='dm' and n<>1) then perform nova_private.fail(400,'Choose valid friends.'); end if;
   for t in select jsonb_array_elements_text(d->'ids') loop
    if not nova_private.friend(x,t) then perform nova_private.fail(403,'Choose accepted friends.'); end if;
   end loop;
   if k='dm' then
    t:=d->'ids'->>0;
    select a.room into r from nova_private.members a join nova_private.members b on a.room=b.room
     join nova_private.rooms q on q.id=a.room where q.kind='dm' and a.uid=x and b.uid=t limit 1;
    if r is not null then return jsonb_build_object('id',r); end if;
   end if;
   insert into nova_private.rooms(kind,name,owner) values(k,case when k='dm' then 'Direct message' else d->>'name' end,x) returning id into r;
   insert into nova_private.members values(r,x,'joined');
   for t in select distinct jsonb_array_elements_text(d->'ids') loop
    insert into nova_private.members values(r,t,case when k='dm' then 'joined' else 'pending' end);
   end loop;
   return jsonb_build_object('id',r);
 elsif p_action='room/respond' then
   select q.owner into t from nova_private.rooms q join nova_private.members m on m.room=q.id where q.id=r and m.uid=x and m.status='pending';
   if t is null then perform nova_private.fail(404,'Invitation not found.'); end if;
   if d->>'accept'='true' and nova_private.friend(x,t) and not exists(select 1 from nova_private.members where room=r and nova_private.blocked(x,uid)) then
    update nova_private.members set status='joined' where room=r and uid=x;
   else delete from nova_private.members where room=r and uid=x; end if;
   return '{"ok":true}';
 elsif p_action='room/leave' then
   delete from nova_private.members m using nova_private.rooms q where q.id=m.room and q.kind='group' and m.room=r and m.uid=x;
   return '{"ok":true}';
 elsif p_action in ('messages','message') then
   if not nova_private.room_ok(r,x) then perform nova_private.fail(403,'Room access denied.'); end if;
   if p_action='messages' then return nova_private.room_messages(r,x); end if;
   insert into nova_private.messages(room,sender,body,invite) values(r,x,d->>'text',d->>'invite') returning id into z;
   return jsonb_build_object('id',z);
 elsif p_action='call/join' then
   if r=nova_private.global_room() or not nova_private.room_ok(r,x) then perform nova_private.fail(403,'Calls work in private chats and groups.'); end if;
   -- One at a time, so whoever comes second always sees who came first and connects to them.
   perform 1 from nova_private.rooms where id=r for update;
   delete from nova_private.call_people where uid=x or seen<now()-interval '45 seconds';
   delete from nova_private.events where uid=x;
   select coalesce(jsonb_agg(uid order by joined,uid),'[]') into v from nova_private.call_people where room=r;
   insert into nova_private.call_people(room,uid) values(r,x);
   return jsonb_build_object('others',v);
 elsif p_action='call/leave' then
   delete from nova_private.call_people where uid=x; return '{"ok":true}';
 elsif p_action='call/signal' then
   if nova_private.blocked(x,t) or not exists(select 1 from nova_private.call_people a join nova_private.call_people b using(room) where a.uid=x and b.uid=t and x<>t) then
    perform nova_private.fail(404,'They are not in this call.'); end if;
   insert into nova_private.events(uid,payload) values(t,jsonb_build_object('type','signal','from',x,'signal',d->'signal'));
   return '{"ok":true}';
 end if;
 if p_action in ('sync','home') then
   if d->>'call'='true' then update nova_private.call_people set seen=now() where uid=x; end if;
   -- A crashed or closed Nova stops syncing, so it drops out of its call.
   delete from nova_private.call_people where seen<now()-interval '45 seconds';
   delete from nova_private.sessions where expires<now();
   delete from nova_private.rates where started<now()-interval '1 hour';
   delete from nova_private.events where created<now()-interval '5 minutes';
   delete from nova_private.invites where created<now()-interval '1 day';
   delete from nova_private.messages where room=nova_private.global_room() and created<now()-interval '7 days';
   since:=coalesce((d->>'since')::bigint,0);
   select coalesce(jsonb_agg(payload||jsonb_build_object('seq',seq) order by seq),'[]'),greatest(since,coalesce(max(seq),0)) into v,seen_to
    from nova_private.events where uid=x and seq>since;
   result:=jsonb_build_object(
    'me',nova_private.person(x),
    'friends',(select coalesce(jsonb_agg(nova_private.person(case when a=x then b else a end)),'[]') from nova_private.relations where status='accepted' and (a=x or b=x) and not nova_private.blocked(a,b)),
    'requests',(select coalesce(jsonb_agg(nova_private.person(a)),'[]') from nova_private.relations where b=x and status='pending' and not nova_private.blocked(a,b)),
    'global',(select jsonb_build_object('id',id,'kind',kind,'name',name,'status','joined','people','[]'::jsonb,'call','[]'::jsonb,'last',nova_private.last_message(id,x)) from nova_private.rooms where id=nova_private.global_room()),
    'rooms',(select coalesce(jsonb_agg(jsonb_build_object('id',q.id,'kind',q.kind,'name',q.name,'status',m.status,
      'last',case when m.status='joined' then nova_private.last_message(q.id,x) end,
      'call',(select coalesce(jsonb_agg(c.uid order by c.joined,c.uid),'[]') from nova_private.call_people c where c.room=q.id and m.status='joined'),'people',
      (select coalesce(jsonb_agg(nova_private.person(j.uid)),'[]') from nova_private.members j where j.room=q.id and j.status='joined'))),'[]')
      from nova_private.rooms q join nova_private.members m on m.room=q.id where m.uid=x and not exists(select 1 from nova_private.members j where j.room=q.id and j.status='joined' and nova_private.blocked(x,j.uid))),
    'invites',(select coalesce(jsonb_agg(jsonb_build_object('id',i.id,'username',u.username,'display',u.display)),'[]') from nova_private.invites i join nova_private.users u on u.id=i.sender where i.receiver=x and not nova_private.blocked(x,i.sender)),
    'blocks',(select coalesce(jsonb_agg(nova_private.person(b)),'[]') from nova_private.blocks where a=x),
    'events',v,
    'cursor',seen_to);
   -- The chat on screen, when it has something new.
   if r is not null and nova_private.room_ok(r,x) and nova_private.last_message(r,x) is distinct from d->>'have' then
    result:=result||jsonb_build_object('open',nova_private.room_messages(r,x)); end if;
   return result;
 end if;
 perform nova_private.fail(404,'Not found.'); return '{}';
end $$;
drop table nova_private.calls;
