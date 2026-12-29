create schema if not exists nova_private;
revoke all on schema nova_private from public, anon, authenticated;
create table nova_private.approved (id text primary key check(id ~ '^[1-9][0-9]{0,19}$'), voice boolean not null default false, owner boolean not null default false);
create table nova_private.users (id text primary key references nova_private.approved(id) on delete cascade, username text not null, display text not null);
create table nova_private.sessions (hash text primary key, uid text not null references nova_private.users(id) on delete cascade, expires timestamptz not null);
create table nova_private.link_codes (uid text primary key references nova_private.users(id) on delete cascade, hash text not null, expires timestamptz not null default now()+interval '7 days');
create table nova_private.relations (a text not null references nova_private.users(id) on delete cascade, b text not null references nova_private.users(id) on delete cascade, status text not null check(status in ('pending','accepted')), primary key(a,b), check(a<>b));
create table nova_private.blocks (a text not null references nova_private.users(id) on delete cascade, b text not null references nova_private.users(id) on delete cascade, primary key(a,b));
create table nova_private.rooms (id uuid primary key default gen_random_uuid(), kind text not null, name text not null, owner text not null);
create table nova_private.members (room uuid references nova_private.rooms(id) on delete cascade, uid text references nova_private.users(id) on delete cascade, status text not null check(status in ('joined','pending')), primary key(room,uid));
create table nova_private.messages (id uuid primary key default gen_random_uuid(), room uuid references nova_private.rooms(id) on delete cascade, sender text not null, body text not null, invite text, created timestamptz not null default now());
create index on nova_private.messages(room,created desc);
create table nova_private.reports (id uuid primary key default gen_random_uuid(), reporter text not null, target text not null, reason text not null, created timestamptz not null default now());
create table nova_private.invites (id uuid primary key default gen_random_uuid(), sender text not null, receiver text not null, link text not null, created timestamptz not null default now());
create table nova_private.calls (id uuid primary key default gen_random_uuid(), a text not null, b text not null, status text not null, updated timestamptz not null default now(), seen_a timestamptz not null default now(), seen_b timestamptz not null default now());
create table nova_private.events (seq bigint generated always as identity primary key, uid text not null, payload jsonb not null, created timestamptz not null default now());
create index on nova_private.events(uid,seq);
create table nova_private.rates (key text primary key, started timestamptz not null, n integer not null);
create function nova_private.fail(s integer, m text) returns void language plpgsql as $$
begin raise exception using message=m, detail=s::text, errcode='P0001'; end $$;
create function nova_private.blocked(x text,y text) returns boolean language sql stable as $$
select exists(select 1 from nova_private.blocks where (a=x and b=y) or (a=y and b=x)) $$;
create function nova_private.friend(x text,y text) returns boolean language sql stable as $$
select not nova_private.blocked(x,y) and exists(select 1 from nova_private.relations where status='accepted' and ((a=x and b=y) or (a=y and b=x))) $$;
create function nova_private.person(x text) returns jsonb language sql stable as $$
select jsonb_build_object('id',u.id,'username',u.username,'display',u.display,'picture',null,'voice',a.voice)
from nova_private.users u join nova_private.approved a using(id) where u.id=x $$;
create function nova_private.room_ok(r uuid,x text) returns boolean language sql stable as $$
select exists(select 1 from nova_private.members where room=r and uid=x and status='joined')
and not exists(select 1 from nova_private.members where room=r and status='joined' and nova_private.blocked(x,uid)) $$;
create function nova_private.is_owner(x text) returns boolean language sql stable as $$
select exists(select 1 from nova_private.approved where id=x and owner) $$;
-- Only the hash is kept, so a code can be read once, when it is made.
create function nova_private.new_code(x text) returns text language plpgsql as $$
declare raw text:='NOVA'||upper(left(replace(gen_random_uuid()::text,'-',''),12));
begin
 insert into nova_private.link_codes(uid,hash) values(x,encode(sha256(convert_to(raw,'UTF8')),'hex'))
 on conflict(uid) do update set hash=excluded.hash,expires=excluded.expires;
 return left(raw,4)||'-'||substr(raw,5,4)||'-'||substr(raw,9,4)||'-'||substr(raw,13,4);
end $$;
-- Run once in the SQL editor to set up the person who invites everyone else.
create function nova_private.make_owner(p_id text,p_username text) returns text language plpgsql as $$
begin
 insert into nova_private.approved(id,owner) values(p_id,true) on conflict(id) do update set owner=true;
 insert into nova_private.users(id,username,display) values(p_id,p_username,p_username) on conflict(id) do update set username=excluded.username;
 return nova_private.new_code(p_id);
end $$;

create function public.nova_social(p_action text, p_actor text, p_data jsonb)
returns jsonb language plpgsql security definer set search_path=pg_catalog,nova_private as $$
declare
 x text:=p_actor; d jsonb:=coalesce(p_data,'{}'::jsonb); t text:=d->>'id';
 r uuid; z uuid; v jsonb; result jsonb; n integer; since bigint; seen bigint; k text; c nova_private.calls%rowtype;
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
 if p_action='link' then
   delete from nova_private.link_codes lc using nova_private.users u
    where u.id=lc.uid and lower(u.username)=lower(d->>'username') and lc.hash=d->>'codeHash' and lc.expires>now() returning lc.uid into t;
   if t is null then perform nova_private.fail(400,'That username and code do not match, or the code was used or expired. Ask for a new invite.'); end if;
   insert into nova_private.sessions values(d->>'tokenHash',t,now()+interval '60 days');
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
 if p_action in ('member/invite','member/remove') then
   if not nova_private.is_owner(x) then perform nova_private.fail(403,'Only the owner can manage members.'); end if;
   if p_action='member/invite' then
    insert into nova_private.approved(id) values(t) on conflict do nothing;
    insert into nova_private.users(id,username,display) values(t,d->>'username',d->>'display')
    on conflict(id) do update set username=excluded.username,display=excluded.display;
    return jsonb_build_object('username',d->>'username','code',nova_private.new_code(t));
   end if;
   if nova_private.is_owner(t) then perform nova_private.fail(400,'An owner cannot be removed here.'); end if;
   delete from nova_private.calls where a=t or b=t;
   delete from nova_private.approved where id=t;
   return '{"ok":true}';
 end if;
 if p_action='profile' then
   select id into t from nova_private.users where lower(username)=lower(d->>'username');
   if t is null or t=x or nova_private.blocked(x,t) then perform nova_private.fail(404,'Account not found.'); end if;
   return nova_private.person(t);
 end if;
 if p_action in ('friend/request','friend/respond','friend/remove','block','unblock','report','invite/request','call/start') then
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
   if p_action='block' then insert into nova_private.blocks values(x,t) on conflict do nothing; end if;
   delete from nova_private.relations where (a=x and b=t) or (a=t and b=x);
   delete from nova_private.members where room in (select id from nova_private.rooms where kind='dm') and uid in (x,t)
    and room in (select room from nova_private.members where uid=x intersect select room from nova_private.members where uid=t);
   for c in select * from nova_private.calls where (a=x and b=t) or (a=t and b=x) loop
    insert into nova_private.events(uid,payload) values(c.a,jsonb_build_object('type','call-end','id',c.id)),(c.b,jsonb_build_object('type','call-end','id',c.id));
    delete from nova_private.calls where id=c.id;
   end loop;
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
   r:=(d->>'room')::uuid;
   select q.owner into t from nova_private.rooms q join nova_private.members m on m.room=q.id where q.id=r and m.uid=x and m.status='pending';
   if t is null then perform nova_private.fail(404,'Invitation not found.'); end if;
   if d->>'accept'='true' and nova_private.friend(x,t) and not exists(select 1 from nova_private.members where room=r and nova_private.blocked(x,uid)) then
    update nova_private.members set status='joined' where room=r and uid=x;
   else delete from nova_private.members where room=r and uid=x; end if;
   return '{"ok":true}';
 elsif p_action in ('messages','message') then
   r:=(d->>'room')::uuid;
   if not nova_private.room_ok(r,x) then perform nova_private.fail(403,'Room access denied.'); end if;
   if p_action='message' then
    insert into nova_private.messages(room,sender,body,invite) values(r,x,d->>'text',d->>'invite') returning id into z;
    return jsonb_build_object('id',z);
   end if;
   select coalesce(jsonb_agg(to_jsonb(q) order by q.created,q.id),'[]') into v from
    (select * from nova_private.messages where room=r order by created desc,id desc limit 80) q;
   return jsonb_build_object('messages',v);
 elsif p_action='call/start' then
   if not nova_private.friend(x,t) or not exists(select 1 from nova_private.approved where id=x and voice)
     or not exists(select 1 from nova_private.approved where id=t and voice) then perform nova_private.fail(403,'Voice requires approved friends.'); end if;
   delete from nova_private.calls where updated<now()-interval '2 hours' or (status='ringing' and updated<now()-interval '1 minute');
   if exists(select 1 from nova_private.calls where a in (x,t) or b in (x,t)) then perform nova_private.fail(409,'Someone is already in a call.'); end if;
   insert into nova_private.calls(a,b,status) values(x,t,'ringing') returning id into z;
   return jsonb_build_object('id',z);
 elsif p_action in ('call/respond','call/signal','call/end') then
   select * into c from nova_private.calls where id=(d->>'id')::uuid and (a=x or b=x) for update;
   if c.id is null then perform nova_private.fail(404,'Call not found.'); end if;
   if p_action='call/respond' then
    if c.b<>x or c.status<>'ringing' then perform nova_private.fail(403,'Call cannot be answered.'); end if;
    if d->>'accept'='true' and nova_private.friend(c.a,c.b) then update nova_private.calls set status='active',updated=now(),seen_a=now(),seen_b=now() where id=c.id;
    else
      delete from nova_private.calls where id=c.id;
      insert into nova_private.events(uid,payload) values(c.a,jsonb_build_object('type','call-end','id',c.id));
    end if;
   elsif p_action='call/signal' then
    if c.status<>'active' or not nova_private.friend(c.a,c.b) then perform nova_private.fail(403,'Call is not active.'); end if;
    insert into nova_private.events(uid,payload) values(case when x=c.a then c.b else c.a end,jsonb_build_object('type','signal','id',c.id,'signal',d->'signal'));
   else
    delete from nova_private.calls where id=c.id;
    insert into nova_private.events(uid,payload) values(case when x=c.a then c.b else c.a end,jsonb_build_object('type','call-end','id',c.id));
   end if;
   return '{"ok":true}';
 end if;
 if p_action in ('sync','home') then
   if p_action='sync' then
    update nova_private.calls set seen_a=case when a=x then now() else seen_a end,seen_b=case when b=x then now() else seen_b end where a=x or b=x;
   end if;
   -- A crashed or closed Nova stops syncing, so its call ends instead of blocking new ones.
   delete from nova_private.calls where status='active' and least(seen_a,seen_b)<now()-interval '45 seconds';
   delete from nova_private.sessions where expires<now();
   delete from nova_private.link_codes where expires<now();
   delete from nova_private.rates where started<now()-interval '1 hour';
   delete from nova_private.events where created<now()-interval '5 minutes';
   delete from nova_private.invites where created<now()-interval '1 day';
   delete from nova_private.calls where updated<now()-interval '2 hours' or (status='ringing' and updated<now()-interval '1 minute');
   since:=coalesce((d->>'since')::bigint,0);
   select coalesce(jsonb_agg(payload||jsonb_build_object('seq',seq) order by seq),'[]'),greatest(since,coalesce(max(seq),0)) into v,seen
    from nova_private.events where uid=x and seq>since;
   result:=jsonb_build_object(
    'me',nova_private.person(x),
    'friends',(select coalesce(jsonb_agg(nova_private.person(case when a=x then b else a end)),'[]') from nova_private.relations where status='accepted' and (a=x or b=x) and not nova_private.blocked(a,b)),
    'requests',(select coalesce(jsonb_agg(nova_private.person(a)),'[]') from nova_private.relations where b=x and status='pending' and not nova_private.blocked(a,b)),
    'rooms',(select coalesce(jsonb_agg(jsonb_build_object('id',q.id,'kind',q.kind,'name',q.name,'status',m.status,
      'last',case when m.status='joined' then coalesce((select t.id::text from nova_private.messages t where t.room=q.id order by t.created desc,t.id desc limit 1),'') end,'people',
      (select coalesce(jsonb_agg(nova_private.person(j.uid)),'[]') from nova_private.members j where j.room=q.id and j.status='joined'))),'[]')
      from nova_private.rooms q join nova_private.members m on m.room=q.id where m.uid=x and not exists(select 1 from nova_private.members j where j.room=q.id and j.status='joined' and nova_private.blocked(x,j.uid))),
    'invites',(select coalesce(jsonb_agg(jsonb_build_object('id',i.id,'username',u.username,'display',u.display)),'[]') from nova_private.invites i join nova_private.users u on u.id=i.sender where i.receiver=x and not nova_private.blocked(x,i.sender)),
    'blocks',(select coalesce(jsonb_agg(nova_private.person(b)),'[]') from nova_private.blocks where a=x),
    'calls',(select coalesce(jsonb_agg(jsonb_build_object('id',id,'peer',case when a=x then b else a end,'initiator',a=x,'status',status)),'[]') from nova_private.calls where a=x or b=x),
    'members',case when nova_private.is_owner(x) then (select jsonb_agg(jsonb_build_object('id',u.id,'username',u.username,
      'joined',exists(select 1 from nova_private.sessions where uid=u.id)) order by lower(u.username)) from nova_private.users u) end,
    'events',v,
    'cursor',seen);
   return result;
 end if;
 perform nova_private.fail(404,'Not found.'); return '{}';
end $$;
revoke all on function public.nova_social(text,text,jsonb) from public,anon,authenticated;
grant execute on function public.nova_social(text,text,jsonb) to service_role;
