-- Called after Roblox confirms who someone is. Only accounts the owner invited get in.
create function public.nova_signin(p_data jsonb)
returns jsonb language plpgsql security definer set search_path=pg_catalog,nova_private as $$
declare t text:=p_data->>'id';
begin
 if not exists(select 1 from nova_private.approved where id=t) then
   perform nova_private.fail(403,'This Roblox account has no invite. Ask the person who runs this Nova Social to invite you.');
 end if;
 insert into nova_private.users(id,username,display) values(t,p_data->>'username',p_data->>'display')
 on conflict(id) do update set username=excluded.username,display=excluded.display;
 -- They no longer need the invite code, so nobody else can use it.
 delete from nova_private.link_codes where uid=t;
 insert into nova_private.sessions values(p_data->>'tokenHash',t,now()+interval '60 days');
 return '{}';
end $$;
revoke all on function public.nova_signin(jsonb) from public,anon,authenticated;
grant execute on function public.nova_signin(jsonb) to service_role;
