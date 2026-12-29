import test from 'node:test';
import assert from 'node:assert/strict';
import { once } from 'node:events';
import { createService, cleanText, validInvite } from '../Resources/Social/core.mjs';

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

test('private OAuth, friendships, messages, invites, groups, calls and blocking',async()=>{
  const config={base:'http://127.0.0.1:1',dbPath:':memory:',clientID:'test',clientSecret:'test',
    turnURLs:['turns:relay.example:5349?transport=tcp'],turnSecret:'test-secret'};
  const {server,db}=createService(config,async(_config,code)=>({
    sub:code,preferred_username:'User'+code,name:'User '+code,picture:null
  }));
  server.listen(0,'127.0.0.1');await once(server,'listening');
  config.base='http://127.0.0.1:'+server.address().port;
  for(const id of ['101','102','103'])db.prepare('INSERT INTO approved VALUES(?,?)').run(id,1);
  async function req(path,body,token,origin=config.base){
    const headers={};if(token)headers.Authorization='Bearer '+token;
    if(body!==undefined){headers['Content-Type']='application/json';headers.Origin=origin;}
    const r=await fetch(config.base+path,{method:body===undefined?'GET':'POST',headers,
      body:body===undefined?undefined:JSON.stringify(body),redirect:'manual'});
    return {status:r.status,data:await r.json()};
  }
  async function login(id){
    const f=(await req('/api/auth/begin',{})).data;
    const start=await fetch(f.url,{redirect:'manual'});
    assert.equal(start.status,302);
    const auth=new URL(start.headers.get('location'));
    assert.equal(auth.searchParams.get('code_challenge_method'),'S256');
    const cb=await fetch(config.base+'/oauth/callback?state='+f.state+'&code='+id);
    const code=(await cb.text()).match(/<h1>([0-9]{6})<\/h1>/)[1];
    assert.equal((await req('/api/auth/finish',{state:f.state,secret:f.secret,code:'000000'})).status,400);
    const finish=await req('/api/auth/finish',{state:f.state,secret:f.secret,code});
    assert.equal(finish.status,200);return finish.data.token;
  }
  try{
    assert.equal((await req('/api/auth/begin',{},null,'https://evil.test')).status,403);
    const a=await login('101'),b=await login('102'),c=await login('103');
    assert.equal((await req('/api/room/create',{kind:'dm',ids:['102']},a)).status,403);
    assert.equal((await req('/api/friend/request',{id:'102'},a)).status,200);
    assert.equal((await req('/api/friend/respond',{id:'101',accept:true},b)).status,200);
    const room=(await req('/api/room/create',{kind:'dm',ids:['102']},a)).data.id;
    assert.ok(room);
    assert.equal((await req('/api/message',{room,text:'Hello'},a)).status,200);
    assert.equal((await req('/api/message',{room,text:'send pics'},a)).status,400);
    assert.equal((await req('/api/messages',{room},b)).data.messages[0].body,'Hello');
    assert.equal((await req('/api/messages',{room},c)).status,403);
    assert.equal((await req('/api/invite/request',{id:'103',link:'https://www.roblox.com/games/123'},a)).status,200);
    const inbox=(await req('/api/sync',undefined,c)).data.invites;
    assert.equal(inbox.length,1);
    assert.equal((await req('/api/invite/respond',{id:inbox[0].id,accept:true},c)).data.link,'https://www.roblox.com/games/123');
    const group=(await req('/api/room/create',{kind:'group',name:'Team',ids:['102']},a)).data.id;
    assert.equal((await req('/api/messages',{room:group},b)).status,403);
    assert.equal((await req('/api/room/respond',{room:group,accept:true},b)).status,200);
    assert.equal((await req('/api/messages',{room:group},b)).status,200);
    const call=(await req('/api/call/start',{id:'102'},a)).data.id;
    assert.ok(call);
    assert.equal((await req('/api/call/respond',{id:call,accept:true},b)).status,200);
    assert.equal((await req('/api/call/signal',{id:call,signal:{type:'offer',data:'test'}},a)).status,200);
    assert.equal((await req('/api/sync',undefined,b)).data.events.some(e=>e.type==='signal'),true);
    assert.equal((await req('/api/ice',{},a)).status,200);
    assert.equal((await req('/api/block',{id:'101'},b)).status,200);
    assert.equal((await req('/api/message',{room,text:'Blocked'},a)).status,403);
    assert.equal((await req('/api/call/start',{id:'102'},a)).status,403);
    assert.equal((await req('/api/logout',{},a)).status,200);
    assert.equal((await req('/api/me',undefined,a)).status,401);
  }finally{await new Promise(resolve=>server.close(resolve));}
});
