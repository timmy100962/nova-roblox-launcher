import test from 'node:test';
import assert from 'node:assert/strict';
import { createFake, loadPGlite, s256 } from './supabase-fixture.mjs';

const pglite=await loadPGlite();
const skip=pglite?false:'Set NOVA_PGLITE to a folder where @electric-sql/pglite is installed.';
const people={amy:{id:101,name:'Amy',displayName:'Amy A'},ben:{id:102,name:'Ben',displayName:'Ben B'},cat:{id:103,name:'Cat',displayName:'Cat C'},
  oldben:{id:102,name:'Ben',displayName:'Ben B'},renamedben:{id:102,name:'BenNew',displayName:'Ben B'}};
async function setup(){
  const fake=await createFake(pglite,people);let ip=0;
  const req=async(path,body,token,headers={})=>{
    const r=await fake.handle(new Request('https://project.test/nova-social'+path,{method:body===undefined?'GET':'POST',
      headers:{'x-forwarded-for':'10.0.0.'+(++ip%250),...(token?{'x-nova-session':token}:{}),...(body===undefined?{}:{'Content-Type':'application/json'}),...headers},
      body:body===undefined?undefined:JSON.stringify(body)}));
    return {status:r.status,data:await r.json()};
  };
  const sql=async(q,p=[])=>(await fake.db.query(q,p)).rows;
  const link=async(username,code)=>(await req('/api/auth/link',{username,code})).data.token;
  const owner=await link('Amy',(await sql("select nova_private.make_owner('101','Amy') as c"))[0].c);
  const invite=async username=>(await req('/api/member/invite',{username},owner)).data.code;
  return {...fake,req,sql,link,owner,invite};
}

test('invite codes: single use, matched to a username, replaceable and expiring',{skip},async()=>{
  const {req,sql,link,owner,invite,db}=await setup();
  assert.match(owner,/^[A-Za-z0-9_-]{43}$/);
  const code=await invite('ben');
  assert.match(code,/^NOVA(-[0-9A-F]{4}){3}$/);
  const attempt=async(username,code)=>(await req('/api/auth/link',{username,code})).status;
  assert.equal(await attempt('Cat',code),400);
  assert.equal(await attempt('Ben','NOVA-0000-0000-0000'),400);
  assert.equal(await attempt('Ben','not a code'),400);
  const ben=await link('ben',' '+code.toLowerCase().replaceAll('-','')+' ');
  assert.equal((await req('/api/me',undefined,ben)).data.username,'Ben');
  assert.equal(await attempt('Ben',code),400,'a code works once');
  const older=await invite('Cat'),newer=await invite('Cat');
  assert.equal(await attempt('Cat',older),400,'a new invite replaces the old one');
  await sql("update nova_private.link_codes set expires=now()-interval '1 second'");
  assert.equal(await attempt('Cat',newer),400,'expired');
  assert.equal((await sql('select count(*)::int as n from nova_private.link_codes where hash like $1',['NOVA%']))[0].n,0,'codes are stored hashed');
  await db.close();
});

test('Roblox sign-in: off until set up, then only for invited accounts',{skip},async()=>{
  const {req,sql,env,oauth,owner,invite,db}=await setup();
  const verifier='v'.repeat(43);
  const signIn=(user,data={})=>req('/api/auth/roblox',{code:oauth.grant(user,s256(verifier)),verifier,...data});
  assert.deepEqual((await req('/api/auth/options')).data,{roblox:''});
  assert.equal((await signIn('ben')).status,503);
  Object.assign(env,{ROBLOX_CLIENT_ID:'8409742002113',ROBLOX_CLIENT_SECRET:'RBX-secret'});
  assert.deepEqual((await req('/api/auth/options')).data,{roblox:'8409742002113'},'the secret stays on the service');

  const stranger=await signIn('ben');
  assert.equal(stranger.status,403);assert.match(stranger.data.error,/invite/);
  assert.equal((await sql('select count(*)::int as n from nova_private.users'))[0].n,1,'a stranger is not added');
  const code=await invite('Ben');
  const {status,data}=await signIn('ben');
  assert.equal(status,200);
  assert.deepEqual((await req('/api/me',undefined,data.token)).data,{id:'102',username:'Ben',display:'Ben B',picture:null,voice:false});
  assert.equal((await req('/api/auth/link',{username:'Ben',code})).status,400,'signing in cancels the unused invite code');
  assert.equal((await signIn('amy')).status,200);
  assert.ok((await req('/api/sync',undefined,owner)).data.members,'the owner stays the owner');

  await signIn('renamedben');
  assert.equal((await req('/api/me',undefined,data.token)).data.username,'BenNew','a new Roblox username is picked up');
  await req('/api/member/remove',{id:'102'},owner);
  assert.equal((await signIn('ben')).status,403,'a removed member cannot sign back in');
  await db.close();
});

test('Roblox sign-in: rejects reused, stolen and malformed codes',{skip},async()=>{
  const {req,env,oauth,db}=await setup();
  Object.assign(env,{ROBLOX_CLIENT_ID:'8409742002113',ROBLOX_CLIENT_SECRET:'RBX-secret'});
  const verifier='v'.repeat(43), send=async(code,v=verifier,headers)=>(await req('/api/auth/roblox',{code,verifier:v},null,headers)).status;
  const code=oauth.grant('amy',s256(verifier));
  assert.equal(await send(code),200);
  assert.equal(await send(code),400,'a code works once');
  assert.equal(await send(oauth.grant('amy',s256(verifier)),'x'.repeat(43)),400,'a code is useless without its verifier');
  for(const bad of [undefined,'','x'.repeat(2001),7])assert.equal(await send(bad),400);
  assert.equal(await send(oauth.grant('amy',s256(verifier)),'short'),400);
  oauth.down=true;assert.equal(await send(oauth.grant('amy',s256(verifier))),503);
  let last;for(let i=0;i<21;i++)last=await send('nope',verifier,{'x-forwarded-for':'10.9.9.9'});
  assert.equal(last,429);
  await db.close();
});

test('only the owner manages members, and removal ends access',{skip},async()=>{
  const {req,sql,link,owner,invite,db}=await setup();
  const ben=await link('Ben',await invite('Ben'));
  assert.equal((await req('/api/member/invite',{username:'Cat'},ben)).status,403);
  assert.equal((await req('/api/member/remove',{id:'101'},ben)).status,403);
  assert.equal((await req('/api/member/invite',{username:'nobody'},owner)).status,404);
  assert.equal((await req('/api/member/invite',{username:'oldben'},owner)).status,404,'a former username is not accepted');
  assert.equal((await req('/api/sync',undefined,ben)).data.members,null);
  assert.deepEqual((await req('/api/sync',undefined,owner)).data.members,[{id:'101',username:'Amy',joined:true},{id:'102',username:'Ben',joined:true}]);
  await invite('Amy');
  assert.ok((await req('/api/sync',undefined,owner)).data.members,'inviting yourself keeps you the owner');
  assert.equal((await req('/api/member/remove',{id:'101'},owner)).status,400);
  assert.equal((await req('/api/member/remove',{id:'102'},owner)).status,200);
  assert.equal((await req('/api/me',undefined,ben)).status,401);
  await sql("update nova_private.sessions set expires=now()+interval '1 day'");
  await req('/api/me',undefined,owner);
  assert.ok((await sql("select expires>now()+interval '59 days' as ok from nova_private.sessions"))[0].ok,'using Nova keeps you signed in');
  await db.close();
});

test('friends, messages, groups, server invites, calls and blocking',{skip},async()=>{
  const {req,sql,link,owner:a,invite,env,db}=await setup();
  Object.assign(env,{TURN_URLS:'turns:relay.example:5349',TURN_SHARED_SECRET:'x'});
  const b=await link('Ben',await invite('Ben')),c=await link('Cat',await invite('Cat'));
  const ok=async(...x)=>{const r=await req(...x);assert.equal(r.status,200,x[0]+' '+JSON.stringify(r.data));return r.data;};
  assert.equal((await req('/api/room/create',{kind:'dm',ids:['102']},a)).status,403);
  await ok('/api/friend/request',{id:'102'},a);
  assert.equal((await req('/api/friend/request',{id:'101'},b)).status,409);
  assert.equal((await ok('/api/sync',undefined,b)).requests[0].username,'Amy');
  await ok('/api/friend/respond',{id:'101',accept:true},b);
  const room=(await ok('/api/room/create',{kind:'dm',ids:['102']},a)).id;
  assert.equal((await ok('/api/room/create',{kind:'dm',ids:['101']},b)).id,room);
  await ok('/api/message',{room,text:'Hello'},a);
  await ok('/api/message',{room,text:'Second',invite:'https://www.roblox.com/games/123/Name'},b);
  const last=async t=>(await ok('/api/sync',undefined,t)).rooms.map(r=>r.last);
  const seen=(await last(b))[0];
  assert.equal(seen,(await ok('/api/messages',{room},a)).messages.at(-1).id,'sync says which message is newest');
  assert.deepEqual(await last(b),[seen],'and does not change until there is a new one');
  assert.deepEqual((await ok('/api/messages',{room},b)).messages.map(m=>[m.body,m.invite]),[['Hello',null],['Second','https://www.roblox.com/games/123']]);
  assert.equal((await req('/api/message',{room,text:'https://example.com'},a)).status,400);
  assert.equal((await req('/api/messages',{room},c)).status,403);
  assert.equal((await req('/api/message',{room,text:'hi'},c)).status,403);
  assert.equal((await req('/api/messages',{room:'nope'},a)).status,400);
  const group=(await ok('/api/room/create',{kind:'group',name:'Team',ids:['102']},a)).id;
  assert.equal((await req('/api/messages',{room:group},b)).status,403);
  await ok('/api/message',{room:group,text:'Before you join'},a);
  assert.ok((await ok('/api/sync',undefined,b)).rooms.some(r=>r.id===group&&r.last===null),'an invited person learns nothing about messages');
  await ok('/api/room/respond',{room:group,accept:true},b);await ok('/api/messages',{room:group},b);
  await ok('/api/invite/request',{id:'103',link:'https://www.roblox.com/games/123'},a);
  const game=(await ok('/api/sync',undefined,c)).invites[0];
  assert.equal((await ok('/api/invite/respond',{id:game.id,accept:true},c)).link,'https://www.roblox.com/games/123');
  await sql('update nova_private.approved set voice=true');
  let call=(await ok('/api/call/start',{id:'102'},a)).id;
  await ok('/api/call/respond',{id:call,accept:true},b);
  await ok('/api/call/signal',{id:call,signal:{type:'offer',data:'test'}},a);
  const first=await ok('/api/sync?since=0',undefined,b);
  assert.deepEqual(first.events.map(e=>e.type),['signal']);
  assert.equal((await ok('/api/sync?since='+first.cursor,undefined,b)).events.length,0,'events arrive once');
  await ok('/api/ice',{},a);
  await sql("update nova_private.calls set seen_a=now()-interval '1 minute'");
  assert.equal((await ok('/api/sync',undefined,b)).calls.length,0,'a call ends when one side disappears');
  await ok('/api/call/start',{id:'102'},a);
  await ok('/api/report',{id:'101',reason:'test'},b);
  await ok('/api/block',{id:'101'},b);
  assert.equal((await req('/api/message',{room,text:'Blocked'},a)).status,403);
  assert.equal((await req('/api/call/start',{id:'102'},a)).status,403);
  assert.equal((await req('/api/profile',{username:'Ben'},a)).status,404);
  assert.equal((await ok('/api/sync',undefined,a)).calls.length,0);
  await ok('/api/logout',{},a);
  assert.equal((await req('/api/me',undefined,a)).status,401);
  await db.close();
});

test('the public key alone reaches nothing, and guessing is limited',{skip},async()=>{
  const {req,handle,db}=await setup();
  for(const role of ['anon','authenticated']){
    for(const q of ["select public.nova_social('me','101','{}')","select public.nova_signin('{\"id\":\"101\"}')","select * from nova_private.messages","select nova_private.make_owner('9','X')"])
      await assert.rejects(db.transaction(async tx=>{await tx.exec('set local role '+role);await tx.query(q);}),/permission denied/,role+': '+q);
  }
  assert.equal((await req('/api/sync')).status,401);
  assert.equal((await req('/api/me',undefined,'x'.repeat(43))).status,401);
  const pre=await handle(new Request('https://project.test/nova-social/api/sync',{method:'OPTIONS'}));
  assert.equal(pre.status,204);assert.match(pre.headers.get('Access-Control-Allow-Headers'),/x-nova-session/);
  let last;for(let i=0;i<21;i++)last=(await req('/api/auth/link',{username:'Amy',code:'NOVA-0000-0000-0000'},null,{'x-forwarded-for':'10.9.9.9'})).status;
  assert.equal(last,429);
  await db.close();
});
