import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createFake, loadPGlite } from './supabase-fixture.mjs';
import { cleanText, codeWords, validInvite } from '../Resources/Social/Supabase/supabase/functions/nova-social/handler.js';

const pglite=await loadPGlite();
const skip=pglite?false:'Set NOVA_PGLITE to a folder where @electric-sql/pglite is installed.';
const people={amy:{id:101,name:'Amy',displayName:'Amy A'},ben:{id:102,name:'Ben',displayName:'Ben B'},cat:{id:103,name:'Cat',displayName:'Cat C'},
  777:{id:104,name:'777',displayName:'Lucky'},gone:{id:105,name:'Gone',displayName:'Gone',isBanned:true}};
async function setup(){
  const roblox=structuredClone(people),fake=await createFake(pglite,roblox);let ip=0;
  const req=async(path,body,token,headers={})=>{
    const r=await fake.handle(new Request('https://project.test/nova-social'+path,{method:body===undefined?'GET':'POST',
      headers:{'x-forwarded-for':'10.0.0.'+(++ip%250),...(token?{'x-nova-session':token}:{}),...(body===undefined?{}:{'Content-Type':'application/json'}),...headers},
      body:body===undefined?undefined:JSON.stringify(body)}));
    return {status:r.status,data:await r.json()};
  };
  const sql=async(q,p=[])=>(await fake.db.query(q,p)).rows;
  const ok=async(...x)=>{const r=await req(...x);assert.equal(r.status,200,x[0]+' '+JSON.stringify(r.data));return r.data;};
  const bio=(username,about)=>{Object.values(roblox).find(p=>p.name===username).about=about;};
  const join=async name=>{
    const {ticket,code,username}=await ok('/api/auth/start',{name});bio(username,'I like games\n'+code);
    const {token}=await ok('/api/auth/check',{ticket});return {token,id:(await ok('/api/me',undefined,token)).id};
  };
  return {...fake,req,ok,sql,join,bio};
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

test('joining: you type a Roblox username or ID',{skip},async()=>{
  const {req,ok,join,db}=await setup();
  const profile=async name=>{const {token}=await join(name);const {username,display,roblox}=await ok('/api/me',undefined,token);return {username,display,roblox};};
  const ben={username:'Ben',display:'Ben B',roblox:'102'};
  assert.deepEqual(await profile('ben'),ben);
  assert.deepEqual(await profile(' @Ben '),ben);
  assert.deepEqual(await profile('102'),ben,'an ID works too');
  assert.deepEqual(await profile('777'),{username:'777',display:'Lucky',roblox:'104'},'a username made of digits still works');
  for(const [bad,status] of [['nobody',404],['999',404],['105',404],['',400],['two words',400],['x'.repeat(21),400],[7,400],[undefined,400]])
    assert.equal((await req('/api/auth/start',{name:bad})).status,status,String(bad));
  for(const old of ['auth/link','auth/roblox','member/invite'])assert.notEqual((await req('/api/'+old,{username:'Ben',code:'x'})).status,200);
  await db.close();
});

test('joining: the code has to be in that Roblox account\'s bio',{skip},async()=>{
  const {req,ok,sql,bio,env,db}=await setup();
  const start=name=>ok('/api/auth/start',{name}),check=ticket=>req('/api/auth/check',{ticket});
  assert.equal(new Set(codeWords).size,128);assert.ok(codeWords.every(w=>/^[a-z]{4,10}$/.test(w)));
  const mine=await start('ben');
  assert.match(mine.code,/^([a-z]+ ){4}[a-z]+$/);assert.equal(mine.username,'Ben');
  let r=await check(mine.ticket);
  assert.equal(r.status,400);assert.match(r.data.error,/Everyone/,'an empty or hidden bio says how to fix it');
  bio('Ben','I like '+mine.code.split(' ').slice(0,4).join(' '));
  r=await check(mine.ticket);assert.equal(r.status,400);assert.match(r.data.error,/not in your Roblox bio/);
  const thief=await start('Ben');
  assert.notEqual(thief.code,mine.code);
  bio('Ben','Hi!\n'+mine.code.toUpperCase()+'.');
  assert.equal((await check(thief.ticket)).status,400,'a code seen in a public bio is no use to anyone else');
  const [until,,secret]=mine.ticket.split('.');
  for(const bad of [until+'.101.'+secret,(+until+60000)+'.102.'+secret,until+'.102.'+'x'.repeat(43),'',null,'1.2.3'])
    assert.ok((await check(bad)).status>=400,String(bad));
  assert.equal((await sql('select count(*)::int n from nova_private.users'))[0].n,0,'nobody got in so far');
  const now=Date.now;Date.now=()=>now()+31*60000;
  try{r=await check(mine.ticket);}finally{Date.now=now;}
  assert.equal(r.status,410);assert.match(r.data.error,/expired/);
  const {token}=await ok('/api/auth/check',{ticket:mine.ticket});
  assert.equal((await ok('/api/me',undefined,token)).username,'Ben');
  r=await req('/api/auth/join',{name:'Ben'});
  assert.equal(r.status,410);assert.match(r.data.error,/Update Nova/,'older copies of Nova are told what to do');
  env.ROBLOX_API_KEY='wrong';assert.equal((await check(mine.ticket)).status,503);
  env.ROBLOX_API_KEY='';assert.equal((await req('/api/auth/start',{name:'Ben'})).status,503,'no code is given out if it could not be checked');
  await db.exec(readFileSync(new URL('../Resources/Social/Supabase/supabase/migrations/20261229000500_bio_check.sql',import.meta.url),'utf8'));
  assert.equal((await sql('select count(*)::int n from nova_private.users'))[0].n,0,'the update signs out people whose names were never checked');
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

test('join button: people see which public server you are in, until you leave, block them or sign out',{skip},async()=>{
  const {req,ok,sql,join,db}=await setup();
  const amy=await join('Amy'),ben=await join('Ben'),cat=await join('Cat'),server='9288d637-d8d6-48c1-89c4-6f21b6ca4335';
  const list=async who=>(await ok('/api/people',{},who.token)).people,playing=async(who,name)=>(await list(who)).find(p=>p.username===name)?.playing;
  assert.equal(await playing(amy,'Ben'),null,'nobody plays yet');
  await ok('/api/playing',{place:'920587237',server,game:'Adopt Me!'},ben.token);
  assert.deepEqual(await playing(amy,'Ben'),{place:'920587237',server,game:'Adopt Me!'});
  assert.deepEqual((await list(amy)).map(p=>p.username),['Ben','Cat'],'people you can join come first');
  await ok('/api/playing',{place:'920587237',server,game:'send pics'},ben.token);
  assert.equal((await playing(amy,'Ben')).game,'Roblox game','a bad name is not shown');
  await sql("update nova_private.playing set seen=now()-interval '6 minutes'");
  assert.equal(await playing(amy,'Ben'),null,'it runs out when Nova stops telling');
  await ok('/api/playing',{place:'1',server,game:'X'},ben.token);assert.equal((await playing(amy,'Ben')).place,'1');
  await ok('/api/playing',{},ben.token);assert.equal(await playing(amy,'Ben'),null,'leaving takes it away');
  for(const bad of [{place:'1',server:'x'},{place:'x',server},{place:'1'},{server}])assert.equal((await req('/api/playing',{...bad,game:'X'},ben.token)).status,400,JSON.stringify(bad));
  await ok('/api/playing',{place:'1',server,game:'X'},ben.token);await ok('/api/block',{id:amy.id},ben.token);
  assert.equal(await playing(amy,'Ben'),undefined,'someone who blocked you');assert.equal((await playing(cat,'Ben')).place,'1');
  await ok('/api/logout',{},ben.token);
  assert.equal((await sql('select count(*)::int n from nova_private.playing'))[0].n,0,'signing out deletes it');
  assert.equal((await req('/api/playing',{place:'1',server,game:'X'})).status,401);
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
  for(const table of ['messages','members',"rooms where kind<>'global'"])assert.equal((await sql('select count(*)::int as n from nova_private.'+table))[0].n,0,table);
  const report=(await sql('select evidence from nova_private.reports'))[0].evidence;
  assert.equal(report.target.username,'Ben');assert.deepEqual(report.messages,['You are mean'],'a report keeps what was said, even after they leave');
  await sql("update nova_private.sessions set expires=now()-interval '1 second'");
  const cat=await join('Cat');await ok('/api/sync',undefined,cat.token);
  assert.deepEqual((await sql('select username from nova_private.users')).map(u=>u.username),['Cat'],'an expired sign-in goes the same way');
  await db.close();
});

test('friends, messages, groups, server invites and blocking',{skip},async()=>{
  const {req,ok,join,db}=await setup();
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
  await ok('/api/report',{id:A.id,reason:'test'},b);
  await ok('/api/block',{id:A.id},b);
  assert.equal((await req('/api/message',{room,text:'Blocked'},a)).status,403);
  await db.close();
});

test('the public key alone reaches nothing, and guessing is limited',{skip},async()=>{
  const {req,handle,db}=await setup();
  for(const role of ['anon','authenticated']){
    for(const q of ["select public.nova_social('me','101','{}')",`select public.nova_signin('{"id":"101"}')`,"select public.nova_people('101',null)","select public.nova_playing('101',null,null,null)","select * from nova_private.playing","select * from nova_private.messages"])
      await assert.rejects(db.transaction(async tx=>{await tx.exec('set local role '+role);await tx.query(q);}),/permission denied/,role+': '+q);
  }
  assert.equal((await req('/api/sync')).status,401);
  assert.equal((await req('/api/me',undefined,'x'.repeat(43))).status,401);
  const pre=await handle(new Request('https://project.test/nova-social/api/sync',{method:'OPTIONS'}));
  assert.equal(pre.status,204);assert.match(pre.headers.get('Access-Control-Allow-Headers'),/x-nova-session/);
  // Supabase ends x-forwarded-for with its own proxy, which is the same for everyone.
  const from=address=>({'cf-connecting-ip':address,'x-forwarded-for':address+','+address+',10.9.9.9'});
  let last;for(let i=0;i<21;i++)last=(await req('/api/auth/start',{name:'nobody'},null,from('10.1.1.1'))).status;
  assert.equal(last,429);
  assert.equal((await req('/api/auth/start',{name:'nobody'},null,from('10.1.1.2'))).status,404,'one person cannot use up the limit for everyone');
  await db.close();
});

test('a chat is deleted once it has nobody to show it to',{skip},async()=>{
  const {ok,join,sql,db}=await setup();
  const amy=await join('Amy'),ben=await join('Ben'),cat=await join('Cat');
  const left=async()=>(await sql("select (select count(*)::int from nova_private.rooms where kind<>'global') rooms,(select count(*)::int from nova_private.messages) messages"))[0];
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

test('global chat: everyone reads and writes in one place',{skip},async()=>{
  const {req,ok,sql,join,db}=await setup();
  const amy=await join('Amy'),ben=await join('Ben'),cat=await join('Cat');
  const {id:room,name}=(await ok('/api/sync',undefined,amy.token)).global;
  assert.equal(name,'Global chat');
  const read=async who=>{const {messages,people}=await ok('/api/messages',{room},who.token);return messages.map(m=>people.find(p=>p.id===m.sender).username+': '+m.body);};
  await ok('/api/message',{room,text:'Hi all'},amy.token);await ok('/api/message',{room,text:'Hey'},ben.token);
  assert.deepEqual(await read(cat),['Amy: Hi all','Ben: Hey']);
  assert.equal((await ok('/api/messages',{room},cat.token)).people.find(p=>p.username==='Amy').roblox,'101','messages come with who wrote them');
  assert.equal((await req('/api/message',{room,text:'https://example.com'},amy.token)).status,400,'the text filter applies here too');
  // One request brings the open chat's new messages, and nothing when there are none.
  const sync=(who,have)=>ok('/api/sync?room='+room+'&have='+have,undefined,who.token),first=await sync(cat,'');
  assert.equal(first.open.messages.length,2);assert.equal(first.open.last,first.global.last);
  assert.equal((await sync(cat,first.open.last)).open,undefined);
  await ok('/api/report',{id:ben.id,reason:'Spam'},cat.token);
  assert.deepEqual((await sql('select evidence from nova_private.reports'))[0].evidence.messages,['Hey'],'a report keeps what they said in global chat');
  await ok('/api/block',{id:ben.id},cat.token);
  assert.deepEqual(await read(cat),['Amy: Hi all'],'you stop seeing someone you blocked');
  assert.deepEqual(await read(amy),['Amy: Hi all','Ben: Hey'],'everyone else still sees them');
  assert.notEqual((await ok('/api/sync',undefined,cat.token)).global.last,(await ok('/api/sync',undefined,amy.token)).global.last,'and a blocked person never makes it look unread');
  let last;for(let i=0;i<11;i++)last=(await req('/api/message',{room,text:'spam '+i},amy.token)).status;
  assert.equal(last,429,'nobody can flood it');
  for(const who of [amy,ben,cat])await ok('/api/logout',{},who.token);
  assert.deepEqual((await sql('select kind,(select count(*)::int from nova_private.messages) messages from nova_private.rooms')),[{kind:'global',messages:0}],'global chat stays when everyone leaves');
  const dan=await join('Amy');await ok('/api/message',{room,text:'Old'},dan.token);
  await sql("update nova_private.messages set created=now()-interval '8 days'");
  await ok('/api/sync',undefined,dan.token);assert.deepEqual(await read(dan),[],'it forgets after a week');
  await db.close();
});

test('groups: made from private chats, which stay as they are',{skip},async()=>{
  const {req,ok,join,db}=await setup();
  const amy=await join('Amy'),ben=await join('Ben'),cat=await join('Cat');
  const dm=async who=>{const {id}=await ok('/api/room/create',{kind:'dm',ids:[who.id]},amy.token);await ok('/api/message',{room:id,text:'Just us'},amy.token);return id;};
  const chats=[await dm(ben),await dm(cat)];
  const {id:group}=await ok('/api/room/create',{kind:'group',ids:[ben.id,cat.id]},amy.token);
  const rooms=async who=>(await ok('/api/sync',undefined,who.token)).rooms;
  assert.deepEqual((await rooms(amy)).map(r=>r.id).sort(),[...chats,group].sort(),'the private chats are still there');
  assert.deepEqual((await ok('/api/messages',{room:group},amy.token)).messages,[],'old messages are not copied');
  for(const who of [ben,cat])await ok('/api/room/respond',{room:group,accept:true},who.token);
  await ok('/api/message',{room:group,text:'Hi both'},amy.token);
  assert.equal((await ok('/api/messages',{room:group},cat.token)).messages.length,1);
  await ok('/api/room/leave',{room:group},ben.token);
  assert.ok(!(await rooms(ben)).some(r=>r.id===group));
  assert.equal((await req('/api/messages',{room:group},ben.token)).status,403);
  assert.deepEqual((await rooms(cat)).find(r=>r.id===group).people.map(p=>p.username).sort(),['Amy','Cat']);
  await ok('/api/room/leave',{room:chats[0]},ben.token);
  assert.ok((await rooms(ben)).some(r=>r.id===chats[0]),'only groups can be left');
  await db.close();
});

test('calls: in a private chat or a group',{skip},async()=>{
  const {req,ok,sql,join,env,db}=await setup();
  const amy=await join('Amy'),ben=await join('Ben'),cat=await join('Cat');
  const {id:dm}=await ok('/api/room/create',{kind:'dm',ids:[ben.id]},amy.token);
  const sync=(who,since=0)=>ok('/api/sync?call=1&since='+since,undefined,who.token),inCall=async(who,room)=>(await sync(who)).rooms.find(r=>r.id===room).call;
  assert.equal((await sync(amy)).voiceAvailable,false);
  assert.equal((await req('/api/call/join',{room:dm},amy.token)).status,403,'no calls without a relay, because a direct call shows your address');
  Object.assign(env,{TURN_URLS:'turn:relay.example:3478',TURN_USERNAME:'nova',TURN_PASSWORD:'pass'});
  assert.equal((await sync(amy)).voiceAvailable,true);
  const mine=await ok('/api/call/join',{room:dm},amy.token);
  assert.deepEqual(mine,{others:[],ice:{urls:['turn:relay.example:3478'],username:'nova',credential:'pass'}});
  assert.deepEqual(await inCall(ben,dm),[amy.id],'the other person sees the call');
  Object.assign(env,{TURN_SHARED_SECRET:'x'});
  const {others,ice}=await ok('/api/call/join',{room:dm},ben.token);
  assert.deepEqual(others,[amy.id]);assert.match(ice.username,/^\d+:/);assert.ok(+ice.username.split(':')[0]>Date.now()/1000+3600);
  await ok('/api/call/signal',{id:amy.id,signal:{type:'offer',data:'sdp'}},ben.token);
  const got=await sync(amy);
  assert.deepEqual(got.events.map(({type,from,signal})=>({type,from,signal})),[{type:'signal',from:ben.id,signal:{type:'offer',data:'sdp'}}]);
  assert.equal((await sync(amy,got.cursor)).events.length,0,'events arrive once');
  assert.equal((await req('/api/call/signal',{id:amy.id,signal:{type:'offer',data:'sdp'}},cat.token)).status,404,'strangers cannot reach into a call');
  assert.equal((await req('/api/call/join',{room:dm},cat.token)).status,403);
  assert.equal((await req('/api/call/join',{room:(await sync(cat)).global.id},cat.token)).status,403,'no calls in global chat');
  const {id:group}=await ok('/api/room/create',{kind:'group',ids:[ben.id,cat.id]},amy.token);
  assert.equal((await req('/api/call/join',{room:group},cat.token)).status,403,'join the group first');
  for(const who of [ben,cat])await ok('/api/room/respond',{room:group,accept:true},who.token);
  await ok('/api/call/join',{room:group},amy.token);
  assert.deepEqual(await inCall(ben,dm),[ben.id],'you are in one call at a time');
  await ok('/api/call/join',{room:group},ben.token);
  assert.deepEqual((await ok('/api/call/join',{room:group},cat.token)).others,[amy.id,ben.id]);
  await ok('/api/call/leave',{},cat.token);assert.deepEqual(await inCall(cat,group),[amy.id,ben.id]);
  await sql("update nova_private.call_people set seen=now()-interval '1 minute' where uid=$1",[ben.id]);
  assert.deepEqual(await inCall(amy,group),[amy.id],'someone whose Nova closed drops out');
  await ok('/api/call/join',{room:group},ben.token);await ok('/api/room/leave',{room:group},ben.token);
  assert.deepEqual(await inCall(amy,group),[amy.id],'leaving the group leaves its call');
  await ok('/api/call/join',{room:group},cat.token);await ok('/api/block',{id:amy.id},cat.token);
  assert.equal((await sql('select count(*)::int n from nova_private.call_people where uid=$1',[cat.id]))[0].n,0,'blocking someone hangs up on them');
  await db.close();
});
