import test from 'node:test';
import assert from 'node:assert/strict';
import { createFake, loadPGlite } from './supabase-fixture.mjs';
import { cleanText, validInvite } from '../Resources/Social/Supabase/supabase/functions/nova-social/handler.js';

const pglite=await loadPGlite();
const skip=pglite?false:'Set NOVA_PGLITE to a folder where @electric-sql/pglite is installed.';
const people={amy:{id:101,name:'Amy',displayName:'Amy A'},ben:{id:102,name:'Ben',displayName:'Ben B'},cat:{id:103,name:'Cat',displayName:'Cat C'},
  777:{id:104,name:'777',displayName:'Lucky'},gone:{id:105,name:'Gone',displayName:'Gone',isBanned:true}};
async function setup(){
  const fake=await createFake(pglite,people);let ip=0;
  const req=async(path,body,token,headers={})=>{
    const r=await fake.handle(new Request('https://project.test/nova-social'+path,{method:body===undefined?'GET':'POST',
      headers:{'x-forwarded-for':'10.0.0.'+(++ip%250),...(token?{'x-nova-session':token}:{}),...(body===undefined?{}:{'Content-Type':'application/json'}),...headers},
      body:body===undefined?undefined:JSON.stringify(body)}));
    return {status:r.status,data:await r.json()};
  };
  const sql=async(q,p=[])=>(await fake.db.query(q,p)).rows;
  const ok=async(...x)=>{const r=await req(...x);assert.equal(r.status,200,x[0]+' '+JSON.stringify(r.data));return r.data;};
  const join=async name=>{const {token}=await ok('/api/auth/join',{name});return {token,id:(await ok('/api/me',undefined,token)).id};};
  return {...fake,req,ok,sql,join};
}

test('text and Roblox invite validation',()=>{
  assert.equal(cleanText('That was damn fun'),'That was damn fun');
  assert.throws(()=>cleanText('send pics'));
  assert.throws(()=>cleanText('email me at test@example.com'));
  assert.throws(()=>cleanText('https://example.com'));
  assert.equal(validInvite('https://www.roblox.com/games/123'), 'https://www.roblox.com/games/123');
  assert.equal(validInvite('https://www.roblox.com.evil.test/games/123'),null);
  assert.equal(validInvite('https://www.roblox.com@evil.test/games/123'),null);
  assert.equal(validInvite('https://www.roblox.com/games/start?placeId=123&gameInstanceId=bad'),null);
});

test('joining: a Roblox username or ID is all you type',{skip},async()=>{
  const {req,ok,join,db}=await setup();
  const profile=async name=>{const {token}=await join(name);const {username,display,roblox}=await ok('/api/me',undefined,token);return {username,display,roblox};};
  const ben={username:'Ben',display:'Ben B',roblox:'102'};
  assert.deepEqual(await profile('ben'),ben);
  assert.deepEqual(await profile(' @Ben '),ben);
  assert.deepEqual(await profile('102'),ben,'an ID works too');
  assert.deepEqual(await profile('777'),{username:'777',display:'Lucky',roblox:'104'},'a username made of digits still works');
  for(const [bad,status] of [['nobody',404],['999',404],['105',404],['',400],['two words',400],['x'.repeat(21),400],[7,400],[undefined,400]])
    assert.equal((await req('/api/auth/join',{name:bad})).status,status,String(bad));
  for(const old of ['auth/link','auth/roblox','member/invite'])assert.notEqual((await req('/api/'+old,{username:'Ben',code:'x'})).status,200);
  await db.close();
});

test('typing the same name on another Mac never opens your chats',{skip},async()=>{
  const {req,ok,join,db}=await setup();
  const amy=await join('Amy'),ben=await join('Ben'),fake=await join('Ben');
  assert.notEqual(ben.id,fake.id);
  const {id:room}=await ok('/api/room/create',{kind:'dm',ids:[ben.id]},amy.token);
  await ok('/api/message',{room,text:'Only for the first Ben'},amy.token);
  assert.equal((await ok('/api/messages',{room},ben.token)).messages.length,1);
  assert.equal((await req('/api/messages',{room},fake.token)).status,403);
  assert.deepEqual((await ok('/api/sync',undefined,fake.token)).rooms,[]);
  await db.close();
});

test('people: everyone here can be found and messaged without a friend request',{skip},async()=>{
  const {req,ok,sql,join,db}=await setup();
  const amy=await join('Amy'),ben=await join('Ben'),cat=await join('Cat');
  const names=async(who,name)=>(await ok('/api/people',name===undefined?{}:{name},who.token)).people.map(p=>p.username);
  assert.deepEqual((await names(amy)).sort(),['Ben','Cat'],'you are not in your own list');
  assert.deepEqual(await names(amy,'be'),['Ben']);
  assert.deepEqual(await names(amy,'_'),[],'search text is not a pattern');
  const seen=async()=>(await ok('/api/people',{},amy.token)).people.find(p=>p.id===cat.id);
  assert.equal((await seen()).online,true);
  await sql("update nova_private.users set seen=now()-interval '1 hour' where id=$1",[cat.id]);
  assert.equal((await seen()).online,false);
  assert.deepEqual(await names(amy),['Ben','Cat'],'people who are here now come first');
  await sql("update nova_private.users set seen=now()-interval '30 days' where id=$1",[cat.id]);
  assert.deepEqual(await names(amy),['Ben'],'people who stopped using it drop out');

  const {id:room}=await ok('/api/room/create',{kind:'dm',ids:[ben.id]},amy.token);
  await ok('/api/message',{room,text:'Hello'},amy.token);
  assert.equal((await ok('/api/room/create',{kind:'dm',ids:[amy.id]},ben.token)).id,room,'both sides share one chat');
  await ok('/api/block',{id:amy.id},ben.token);
  assert.deepEqual(await names(amy),[],'someone who blocked you is hidden from you');
  assert.deepEqual(await names(ben),[],'and you from them');
  const refused=await req('/api/room/create',{kind:'dm',ids:[ben.id]},amy.token);
  assert.equal(refused.status,403);assert.doesNotMatch(refused.data.error,/friend/);
  assert.equal((await req('/api/room/create',{kind:'dm',ids:['123']},amy.token)).status,403);
  await db.close();
});

test('signing out deletes the account and its messages',{skip},async()=>{
  const {req,ok,sql,join,db}=await setup();
  const amy=await join('Amy'),ben=await join('Ben');
  const {id:room}=await ok('/api/room/create',{kind:'dm',ids:[ben.id]},amy.token);
  await ok('/api/message',{room,text:'Secret plan'},amy.token);await ok('/api/message',{room,text:'You are mean'},ben.token);
  await ok('/api/report',{id:ben.id,reason:'Being mean'},amy.token);
  await ok('/api/logout',{},ben.token);
  assert.equal((await req('/api/me',undefined,ben.token)).status,401);
  assert.deepEqual((await ok('/api/people',{},amy.token)).people,[]);
  assert.deepEqual((await ok('/api/sync',undefined,amy.token)).rooms,[]);
  for(const table of ['messages','rooms','members'])assert.equal((await sql('select count(*)::int as n from nova_private.'+table))[0].n,0,table);
  const report=(await sql('select evidence from nova_private.reports'))[0].evidence;
  assert.equal(report.target.username,'Ben');assert.deepEqual(report.messages,['You are mean'],'a report keeps what was said, even after they leave');
  await sql("update nova_private.sessions set expires=now()-interval '1 second'");
  const cat=await join('Cat');await ok('/api/sync',undefined,cat.token);
  assert.deepEqual((await sql('select username from nova_private.users')).map(u=>u.username),['Cat'],'an expired sign-in goes the same way');
  await db.close();
});

test('friends, messages, groups, server invites, calls and blocking',{skip},async()=>{
  const {req,ok,sql,join,env,db}=await setup();
  Object.assign(env,{TURN_URLS:'turns:relay.example:5349',TURN_SHARED_SECRET:'x'});
  const [A,B,C]=[await join('Amy'),await join('Ben'),await join('Cat')],[a,b,c]=[A.token,B.token,C.token];
  await ok('/api/friend/request',{id:B.id},a);
  assert.equal((await req('/api/friend/request',{id:A.id},b)).status,409);
  assert.equal((await ok('/api/sync',undefined,b)).requests[0].username,'Amy');
  await ok('/api/friend/respond',{id:A.id,accept:true},b);
  const room=(await ok('/api/room/create',{kind:'dm',ids:[B.id]},a)).id;
  assert.equal((await ok('/api/room/create',{kind:'dm',ids:[A.id]},b)).id,room);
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
  const group=(await ok('/api/room/create',{kind:'group',name:'Team',ids:[B.id]},a)).id;
  assert.equal((await req('/api/messages',{room:group},b)).status,403);
  await ok('/api/message',{room:group,text:'Before you join'},a);
  assert.ok((await ok('/api/sync',undefined,b)).rooms.some(r=>r.id===group&&r.last===null),'an invited person learns nothing about messages');
  await ok('/api/room/respond',{room:group,accept:true},b);await ok('/api/messages',{room:group},b);
  await ok('/api/invite/request',{id:C.id,link:'https://www.roblox.com/games/123'},a);
  const game=(await ok('/api/sync',undefined,c)).invites[0];
  assert.equal((await ok('/api/invite/respond',{id:game.id,accept:true},c)).link,'https://www.roblox.com/games/123');
  await sql('update nova_private.approved set voice=true');
  let call=(await ok('/api/call/start',{id:B.id},a)).id;
  await ok('/api/call/respond',{id:call,accept:true},b);
  await ok('/api/call/signal',{id:call,signal:{type:'offer',data:'test'}},a);
  const first=await ok('/api/sync?since=0',undefined,b);
  assert.deepEqual(first.events.map(e=>e.type),['signal']);
  assert.equal((await ok('/api/sync?since='+first.cursor,undefined,b)).events.length,0,'events arrive once');
  await ok('/api/ice',{},a);
  await sql("update nova_private.calls set seen_a=now()-interval '1 minute'");
  assert.equal((await ok('/api/sync',undefined,b)).calls.length,0,'a call ends when one side disappears');
  await ok('/api/call/start',{id:B.id},a);
  await ok('/api/report',{id:A.id,reason:'test'},b);
  await ok('/api/block',{id:A.id},b);
  assert.equal((await req('/api/message',{room,text:'Blocked'},a)).status,403);
  assert.equal((await req('/api/call/start',{id:B.id},a)).status,403);
  assert.equal((await ok('/api/sync',undefined,a)).calls.length,0);
  await db.close();
});

test('the public key alone reaches nothing, and guessing is limited',{skip},async()=>{
  const {req,handle,db}=await setup();
  for(const role of ['anon','authenticated']){
    for(const q of ["select public.nova_social('me','101','{}')",`select public.nova_signin('{"id":"101"}')`,"select public.nova_people('101',null)","select * from nova_private.messages"])
      await assert.rejects(db.transaction(async tx=>{await tx.exec('set local role '+role);await tx.query(q);}),/permission denied/,role+': '+q);
  }
  assert.equal((await req('/api/sync')).status,401);
  assert.equal((await req('/api/me',undefined,'x'.repeat(43))).status,401);
  const pre=await handle(new Request('https://project.test/nova-social/api/sync',{method:'OPTIONS'}));
  assert.equal(pre.status,204);assert.match(pre.headers.get('Access-Control-Allow-Headers'),/x-nova-session/);
  // Supabase ends x-forwarded-for with its own proxy, which is the same for everyone.
  const from=address=>({'cf-connecting-ip':address,'x-forwarded-for':address+','+address+',10.9.9.9'});
  let last;for(let i=0;i<21;i++)last=(await req('/api/auth/join',{name:'nobody'},null,from('10.1.1.1'))).status;
  assert.equal(last,429);
  assert.equal((await req('/api/auth/join',{name:'nobody'},null,from('10.1.1.2'))).status,404,'one person cannot use up the limit for everyone');
  await db.close();
});

test('a chat is deleted once it has nobody to show it to',{skip},async()=>{
  const {ok,join,sql,db}=await setup();
  const amy=await join('Amy'),ben=await join('Ben'),cat=await join('Cat');
  const left=async()=>(await sql('select (select count(*)::int from nova_private.rooms) rooms,(select count(*)::int from nova_private.messages) messages'))[0];
  const dm=(await ok('/api/room/create',{kind:'dm',ids:[ben.id]},amy.token)).id;
  await ok('/api/message',{room:dm,text:'Hello'},amy.token);
  const group=(await ok('/api/room/create',{kind:'group',name:'Obby',ids:[cat.id]},amy.token)).id;
  await ok('/api/room/respond',{room:group,accept:true},cat.token);
  await ok('/api/message',{room:group,text:'Hello both'},cat.token);
  await ok('/api/block',{id:amy.id},ben.token);
  assert.deepEqual(await left(),{rooms:1,messages:1},'blocking deletes the private chat and leaves the group');
  await ok('/api/logout',{},amy.token);
  assert.deepEqual(await left(),{rooms:1,messages:1},'the group stays while someone is in it');
  await ok('/api/logout',{},cat.token);
  assert.deepEqual(await left(),{rooms:0,messages:0});
  await db.close();
});
