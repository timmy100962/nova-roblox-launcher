'use strict';
const $=id=>document.getElementById(id);
const native=()=>window.webkit?.messageHandlers?.nova;
let backend={mode:'legacy'};
let compact=new URLSearchParams(location.search).get('compact')==='1';
if (compact) document.body.classList.add('compact');
const state={token:'',me:null,sync:null,room:null,people:new Map(),cursor:0,flow:null,profile:null,
  view:null,invite:null,messages:[],drafts:new Map(),call:null,pc:null,stream:null,ice:null,pending:[],busy:false,voiceReady:false};
function el(tag,txt,cls){const n=document.createElement(tag);if(txt!==undefined&&txt!==null)n.textContent=txt;if(cls)n.className=cls;return n;}
function button(label,fn,cls){const b=el('button',label,cls);b.type='button';b.onclick=()=>Promise.resolve().then(fn).catch(err=>notice(err.message));return b;}
function row(...items){const n=el('div',null,'row');n.append(...items.filter(Boolean));return n;}
function stack(...items){const n=el('div',null,'stack');n.append(...items.filter(Boolean));return n;}
function panel(...items){const n=stack(...items);n.classList.add('panel');return n;}
function notice(t){$('notice').textContent=t||'';}
async function bridge(action,extra={}){return native()?await native().postMessage({action,...extra}):null;}
const sessionHeader=()=>backend.mode==='supabase'?{'x-nova-session':state.token}:{Authorization:'Bearer '+state.token};
async function api(path,body,auth=true){
  const headers={};if(backend.mode==='supabase')headers.apikey=backend.key;if(auth&&state.token)Object.assign(headers,sessionHeader());
  if(body!==undefined)headers['Content-Type']='application/json';
  const r=await fetch((backend.base||'')+path,{method:body===undefined?'GET':'POST',headers,body:body===undefined?undefined:JSON.stringify(body),cache:'no-store'})
    .catch(()=>{throw Error('Could not reach Nova Social. Check your connection, or ask the person who runs it whether it is online.');});
  const data=await r.json().catch(()=>({}));if(!r.ok){if(r.status===401&&auth){await clearSession();renderLogin();}throw Error(data.error||data.message||'Request failed.');}return data;
}
async function saveSession(t){state.token=t;if(native())await bridge('saveSession',{token:t});else sessionStorage.setItem('novaSession',t);}
async function clearSession(){state.token='';state.me=null;state.sync=null;state.room=null;state.cursor=0;state.profile=null;state.view=null;state.invite=null;
  if(native())await bridge('saveSession',{token:''});else sessionStorage.removeItem('novaSession');closePeer();}
function avatar(p){const fallback=el('div',String(p?.display||p?.username||'?').slice(0,1).toUpperCase(),'avatar');
  if(!p?.picture)return fallback;
  try{const u=new URL(p.picture);if(u.protocol!=='https:'||u.hostname!=='tr.rbxcdn.com')return fallback;
    const img=el('img',null,'avatar');img.alt='';img.src=u.href;img.onerror=()=>img.replaceWith(fallback);return img;}catch{return fallback;}}
function person(p,fn){const b=button('',fn,'person');b.append(avatar(p),stack(el('strong',p.display||p.username),el('small','@'+p.username)));return b;}
async function linked(token){await saveSession(token);backend.username=backend.code='';notice('Account linked.');await refresh();}
async function robloxLogin(slot){
  // Only the Nova app can open the secure sign-in window.
  if(!native())return;
  backend.roblox||=(await api('/api/auth/options',undefined,false).catch(()=>({}))).roblox;
  if(!backend.roblox)return;
  const start=button('Sign in with Roblox',async()=>{
    start.disabled=true;notice('Press Continue, then sign in on the Roblox page.');
    try{await linked((await api('/api/auth/roblox',await bridge('robloxSignIn',{clientID:backend.roblox}),false)).token);}
    finally{start.disabled=false;}
  },'primary');
  slot.append(start,el('p','Or use your one-time invite code.','muted'));
}
function login(){
  if(backend.mode==='supabase'){
    const username=el('input');username.placeholder='Your Roblox username';username.maxLength=20;username.autocomplete='off';username.value=backend.username||'';
    const code=el('input');code.placeholder='Invite code: NOVA-XXXX-XXXX-XXXX';code.maxLength=40;code.autocomplete='off';code.value=backend.code||'';
    const slot=stack();robloxLogin(slot);
    return panel(el('h1','Connect Nova Social'),el('p','You need an invite from the person who runs this Nova Social.','muted'),slot,
      username,code,button('Link account',async()=>linked((await api('/api/auth/link',{username:username.value.trim(),code:code.value},false)).token),'primary'),
      el('small','Nova never needs your Roblox password or cookies. The person who runs this service can read messages and reports.'));
  }
  const box=panel(el('h1','Connect Nova Social'),el('p','Sign in with Roblox to link your identity to this private Nova service.','muted'),
    el('small','The service operator stores messages and reviews reports. Voice is optional and requires permission.'));
  const start=button('Link Roblox account',async()=>{
    state.flow=await api('/api/auth/begin',{},false);
    renderLogin();
  },'primary');box.append(start);
  if(state.flow){
    const a=el('a','Open Roblox sign-in','button primary');a.href=state.flow.url;a.target='_blank';a.rel='noopener noreferrer';
    a.onclick=async e=>{if(native()){e.preventDefault();try{await bridge('openAuth',{url:state.flow.url});}catch(err){notice(err.message);}}};
    const code=el('input');code.placeholder='6-digit code from browser';code.inputMode='numeric';code.maxLength=6;
    box.append(el('p','Complete sign-in in your browser, then enter the code it displays here.','muted'),a,code,
      button('Finish linking',async()=>{const r=await api('/api/auth/finish',{state:state.flow.state,secret:state.flow.secret,code:code.value.trim()},false);
        await saveSession(r.token);state.flow=null;notice('Roblox account linked.');await refresh();},'primary'),
      button('Cancel',()=>{state.flow=null;renderLogin();}));
  }
  return box;
}
function renderLogin(){$('account').replaceChildren();$('callbar').replaceChildren();callSignature='';$('app').replaceChildren(login());}
async function logout(){if(state.call)await endCall();try{await api('/api/logout',{});}finally{await clearSession();renderLogin();notice('Signed out.');}}
function showProfile(p){state.view=null;state.profile=p;render();}
async function openRoom(ids,kind,name){const r=await api('/api/room/create',{ids,kind,name});state.room=r.id;state.profile=null;await refresh();}
async function respondFriend(id,accept){await api('/api/friend/respond',{id,accept});await refresh();}
function friendActions(p){
  const box=stack(row(avatar(p),el('h2',p.display),el('small','@'+p.username)));
  const isFriend=state.sync.friends.some(f=>f.id===p.id);
  if(isFriend){
    box.append(button('Open DM',()=>openRoom([p.id],'dm'), 'primary'),
      button('Remove Nova friend',async()=>{if(confirm('Remove this Nova friend?')){await api('/api/friend/remove',{id:p.id});state.profile=null;state.room=null;await refresh();}}));
    if(p.voice&&state.me.voice&&state.sync.voiceAvailable)box.append(button('Call',()=>startCall(p.id)));
  }else box.append(button('Send friend request',async()=>{await api('/api/friend/request',{id:p.id});notice('Request sent.');state.profile=null;await refresh();},'primary'));
  box.append(button('Invite to a server',()=>directInvite(p.id)));
  box.append(button('Block',async()=>{if(confirm('Block this account?')){await api('/api/block',{id:p.id});state.profile=null;state.room=null;await refresh();}},'danger'),
    button('Report',async()=>{const reason=prompt('Describe the issue for the service moderator.');if(reason){await api('/api/report',{id:p.id,reason});notice('Report sent to the service operator.');}}),
    button('Close profile',()=>{state.profile=null;render();}));
  return box;
}
async function directInvite(id){
  let preset='';if(native()){try{preset=(await bridge('context')).invite||'';}catch{}}
  const link=prompt('Roblox game or server link to send:',preset);if(!link)return;
  await api('/api/invite/request',{id,link});notice('Invite request sent. The recipient chooses whether to open it.');
}
async function invitePrompt(){
  let preset='';if(native()){try{preset=(await bridge('context')).invite||'';}catch{}}
  const link=prompt('Roblox game or server link to share:',preset);if(!link)return;
  if(!state.room)throw Error('Open a conversation first.');
  await api('/api/message',{room:state.room,text:'Game invite',invite:link});await loadMessages();render();notice('Invite sent.');
}
async function loadMessages(){if(!state.room){state.messages=[];return;}
  const room=state.room,last=roomLast(room);const r=await api('/api/messages',{room});state.messages=r.messages;state.loaded={room,last};}
const roomLast=id=>state.sync?.rooms.find(r=>r.id===id)?.last;
let callSignature='';
function renderCallBar(){
  const sig=JSON.stringify([state.sync?.calls||[],state.call?.id,state.call?.status]);
  if(sig===callSignature)return;callSignature=sig;
  const bar=$('callbar');bar.replaceChildren();
  if(!state.sync)return;
  const content=stack();
  for(const c of state.sync.calls){
    if(!c.initiator&&c.status==='ringing')content.append(panel(el('h3','Incoming call from '+(state.sync.friends.find(p=>p.id===c.peer)?.display||'friend')),
      row(button('Accept call',()=>acceptCall(c.id),'primary'),button('Decline',async()=>{await api('/api/call/respond',{id:c.id,accept:false});await refresh();}))));
  }
  if(state.call)content.append(panel(el('strong','Call · '+(state.call.status||'connecting')),
    row(button('Mute / unmute',()=>{if(state.stream)for(const t of state.stream.getAudioTracks())t.enabled=!t.enabled;}),
      button('End call',endCall,'danger'))));
  if(content.childElementCount)bar.append(panel(content));
}
function render(){
  if(!state.me||!state.sync){renderLogin();return;}
  $('account').replaceChildren(row(avatar(state.me),el('small','@'+state.me.username),button('Sign out',logout)));
  const side=stack(el('h2','People'),el('small','Find an approved Nova user by exact Roblox username.'));
  side.classList.add('sidebar');
  const input=el('input');input.placeholder='Roblox username';
  const search=async()=>{const p=await api('/api/profile',{username:input.value});showProfile(p);};
  input.onkeydown=e=>{if(e.key==='Enter')search().catch(x=>notice(x.message));};
  side.append(input,button('Find profile',search));
  for(const i of state.sync.invites||[])side.append(panel(el('small','Game invite · @'+i.username),row(
    button('Open invite',async()=>{const r=await api('/api/invite/respond',{id:i.id,accept:true});if(r.link)await openInvite(r.link);await refresh();}),
    button('Dismiss',async()=>{await api('/api/invite/respond',{id:i.id,accept:false});await refresh();}))));
  for(const p of state.sync.requests)side.append(panel(el('small','Friend request · @'+p.username),
    row(button('Accept',()=>respondFriend(p.id,true)),button('Decline',()=>respondFriend(p.id,false)))));
  side.append(el('h3','Nova friends'));
  for(const p of state.sync.friends)side.append(person(p,()=>showProfile(p)));
  if(!state.sync.friends.length)side.append(el('small','Accepted friends appear here.'));
  side.append(el('div',null,'divider'),el('h3','Conversations'));
  for(const r of state.sync.rooms){
    if(r.status==='pending'){
      side.append(panel(el('small','Group invitation · '+r.name),row(
        button('Join',async()=>{await api('/api/room/respond',{room:r.id,accept:true});await refresh();}),
        button('Decline',async()=>{await api('/api/room/respond',{room:r.id,accept:false});await refresh();}))));continue;
    }
    side.append(button(r.kind==='dm'?(r.people.find(p=>p.id!==state.me.id)?.display||'Direct message'):r.name,
      async()=>{state.room=r.id;state.profile=null;state.view=null;await loadMessages();render();},'room '+(state.room===r.id?'selected':'')));
  }
  if(state.sync.friends.length)side.append(button('Create group',groupForm));
  if(state.sync.members)side.append(button('Manage members',()=>{state.view='members';state.profile=null;render();}));
  if(state.sync.blocks?.length){
    side.append(el('h3','Blocked accounts'));
    for(const p of state.sync.blocks)side.append(row(el('small','@'+p.username),button('Unblock',async()=>{
      await api('/api/unblock',{id:p.id});await refresh();
    })));
  }
  const content=stack();
  if(state.profile)content.append(panel(friendActions(state.profile)));
  else if(state.view==='group')content.append(groupFormView());
  else if(state.view==='members')content.append(membersView());
  else if(state.room){
    const room=state.sync.rooms.find(r=>r.id===state.room);
    if(!room){state.room=null;content.append(el('p','Conversation unavailable.','muted'));}
    else{
      content.append(row(el('h2',room.kind==='dm'?(room.people.find(p=>p.id!==state.me.id)?.display||'DM'):room.name),
        button('Invite to server',invitePrompt)));
      const msgs=el('div',null,'messages');msgs.id='messages';
      fillMessages(msgs,room);
      const roomID=state.room;
      const text=el('textarea');text.placeholder='Write a message';text.maxLength=500;text.rows=2;
      text.value=state.drafts.get(roomID)||'';text.oninput=()=>state.drafts.set(roomID,text.value);
      const send=async()=>{if(!text.value.trim())return;await api('/api/message',{room:roomID,text:text.value});
        state.drafts.delete(roomID);text.value='';await loadMessages();render();};
      text.onkeydown=e=>{if(e.key==='Enter'&&!e.shiftKey){e.preventDefault();send().catch(x=>notice(x.message));}};
      content.append(msgs,text,button('Send',send,'primary'));
    }
  }else content.append(panel(el('h2','Nova Social'),el('p','Select a friend or conversation. Friend requests must be accepted before messaging or calling.','muted'),
      el('small','Messages are visible to conversation members and may be reviewed when reported.')));
  const layout=el('div',null,'layout');layout.append(side,panel(content));$('app').replaceChildren(layout);
}
function fillMessages(box,room){
  box.replaceChildren();
  for(const m of state.messages){
    const sender=room.people.find(p=>p.id===m.sender);
    const bubble=el('div',null,'bubble');bubble.append(el('strong',sender?.display||'Nova user'),el('div',m.body));
    if(m.invite)bubble.append(button('Open Roblox invite',()=>openInvite(m.invite),'primary'));
    box.append(bubble);
  }
}
function drawMessages(){
  const box=$('messages'),room=state.sync?.rooms.find(r=>r.id===state.room);
  if(!box||!room)return;
  const atBottom=box.scrollHeight-box.scrollTop-box.clientHeight<30;
  fillMessages(box,room);if(atBottom)box.scrollTop=box.scrollHeight;
}
function groupForm(){state.view='group';state.profile=null;render();}
function membersView(){
  const name=el('input');name.placeholder='Roblox username';name.maxLength=20;name.autocomplete='off';
  const invite=async username=>{state.invite=await api('/api/member/invite',{username});await refresh();render();};
  const box=stack(el('h2','Members'),el('p','Only people you invite can join. An invite works once and expires after 7 days.','muted'),
    name,button('Create invite',()=>invite(name.value.trim()),'primary'));
  if(state.invite)box.append(panel(el('strong','Invite for @'+state.invite.username),
    el('p','Send it privately. They paste it in Nova under Social, then Service settings.','muted'),
    row(button('Copy invite',async()=>{await bridge('copyInvite',state.invite);notice('Invite copied.');},'primary'),el('small','Code only: '+state.invite.code))));
  for(const m of state.sync.members){
    const me=m.id===state.me.id;
    box.append(row(el('span','@'+m.username+(me?' (you)':m.joined?'':' (not linked yet)'),'grow'),button('New invite',()=>invite(m.username)),
      me?null:button('Remove',async()=>{if(confirm('Remove @'+m.username+' from Nova Social?')){
        await api('/api/member/remove',{id:m.id});if(state.invite?.username===m.username)state.invite=null;await refresh();render();}},'danger')));
  }
  box.append(button('Close',()=>{state.view=null;state.invite=null;render();}));return box;
}
function groupFormView(){
  const name=el('input');name.placeholder='Group name';name.maxLength=40;
  const chosen=new Set(),box=stack(el('h2','Invite friends to a group'),name);
  for(const p of state.sync.friends){
    const check=el('input');check.type='checkbox';check.onchange=()=>check.checked?chosen.add(p.id):chosen.delete(p.id);
    const label=el('label',null,'check');label.append(check,el('span',p.display+' @'+p.username));box.append(label);
  }
  box.append(button('Send group invitations',async()=>{if(!chosen.size)throw Error('Choose at least one friend.');
    const ids=[...chosen],title=name.value||'Nova group';state.view=null;await openRoom(ids,'group',title);},'primary'),
    button('Cancel',()=>{state.view=null;render();}));return box;
}
async function openInvite(url){if(native())await bridge('openInvite',{url});else window.open(url,'_blank','noopener,noreferrer');}
async function prepareVoice(){
  if(!navigator.mediaDevices?.getUserMedia||!window.RTCPeerConnection)throw Error('Voice is unavailable in this browser.');
  const ice=await api('/api/ice',{});
  const stream=await navigator.mediaDevices.getUserMedia({audio:true,video:false});
  state.stream=stream;state.ice=ice;
}
async function startCall(id){
  if(state.call)throw Error('End the current call first.');
  await prepareVoice();
  try{const r=await api('/api/call/start',{id});state.call={id:r.id,initiator:true,status:'ringing'};await refresh();}
  catch(e){closePeer();throw e;}
}
async function acceptCall(id){
  if(state.call)throw Error('End the current call first.');
  await prepareVoice();
  try{await api('/api/call/respond',{id,accept:true});state.call={id,initiator:false,status:'connecting'};await refresh();}
  catch(e){closePeer();throw e;}
}
function closePeer(){
  if(state.pc){state.pc.onicecandidate=null;state.pc.close();state.pc=null;}
  if(state.stream)for(const t of state.stream.getTracks())t.stop();
  state.stream=null;state.ice=null;state.pending=[];state.call=null;
  $('remoteAudio').srcObject=null;
}
async function endCall(){const id=state.call?.id;closePeer();if(id)await api('/api/call/end',{id});render();}
async function signal(type,data){if(state.call)await api('/api/call/signal',{id:state.call.id,signal:{type,data}});}
async function peer(initiator){
  if(state.pc)return state.pc;
  if(!state.stream||!state.ice||!state.call)throw Error('Voice was not started.');
  const ice=state.ice;
  const pc=new RTCPeerConnection({iceTransportPolicy:'relay',iceServers:[{urls:ice.urls,username:ice.username,credential:ice.credential}]});
  state.pc=pc;
  for(const t of state.stream.getTracks())pc.addTrack(t,state.stream);
  pc.onicecandidate=e=>{if(e.candidate)signal('candidate',JSON.stringify(e.candidate.toJSON())).catch(x=>notice(x.message));};
  pc.ontrack=e=>{const a=$('remoteAudio');a.srcObject=e.streams[0];a.play().catch(()=>notice('Click the audio control to hear the call.'));a.controls=true;};
  pc.onconnectionstatechange=()=>{if(pc.connectionState==='failed')notice('Voice connection failed. End the call and try again.');};
  if(initiator){await pc.setLocalDescription(await pc.createOffer());await signal('offer',JSON.stringify(pc.localDescription));}
  return pc;
}
async function handleSignal(s){
  const pc=await peer(false);
  if(s.type==='offer'||s.type==='answer'){
    await pc.setRemoteDescription(JSON.parse(s.data));
    for(const c of state.pending.splice(0))await pc.addIceCandidate(c);
    if(s.type==='offer'){await pc.setLocalDescription(await pc.createAnswer());await signal('answer',JSON.stringify(pc.localDescription));}
  }else{
    const c=JSON.parse(s.data);if(pc.remoteDescription)await pc.addIceCandidate(c);else state.pending.push(c);
  }
}
async function refresh(){
  if(!state.token||state.busy)return;state.busy=true;
  try{
    if(!state.me)state.me=await api('/api/me');
    const sync=await api('/api/sync?since='+state.cursor);state.sync=sync;
    for(const e of sync.events){
      if(e.type==='call-end'&&state.call?.id===e.id){closePeer();notice('Call ended.');}
      if(e.type==='signal'&&state.call?.id===e.id)await handleSignal(e.signal);
    }
    state.cursor=sync.cursor;
    if(state.call){
      const c=sync.calls.find(c=>c.id===state.call.id);
      if(!c){closePeer();notice('Call ended.');}
      else{state.call.status=c.status;if(c.status==='active'&&state.call.initiator&&!state.pc)await peer(true);}
    }
    // The local service doesn't send `last`, so there it always reloads.
    const last=roomLast(state.room);
    if(state.room&&(last===undefined||state.loaded?.room!==state.room||state.loaded.last!==last))await loadMessages();
    renderCallBar();
    if(!state.profile && !state.profileTried && state.me){
      state.profileTried=true;
      const username=backend.profile||new URLSearchParams(location.search).get('profile');
      if(username){try{state.profile=await api('/api/profile',{username});}catch(e){notice(e.message);}}
    }
    // Avoid replacing an active message draft during polling.
    const focused=document.activeElement;
    if(focused?.tagName==='TEXTAREA'&&$('messages'))drawMessages();
    if(!state.view && (!focused||!['INPUT','TEXTAREA','SELECT'].includes(focused.tagName))){
      const old=$('messages'),atBottom=!old||old.scrollHeight-old.scrollTop-old.clientHeight<30;
      render();const box=$('messages');if(box&&atBottom)box.scrollTop=box.scrollHeight;
    }
  }finally{state.busy=false;}
}
window.addEventListener('beforeunload',()=>{if(state.call&&state.token)fetch((backend.base||'')+'/api/call/end',{method:'POST',
  headers:{'Content-Type':'application/json',...sessionHeader(),...(backend.key?{apikey:backend.key}:{})},body:JSON.stringify({id:state.call.id}),keepalive:true}).catch(()=>{});closePeer();});
// Supabase's free plan allows 500,000 calls a month, so check less often when nobody is looking.
// A call rings for a minute, so stay under that.
let lastInput=Date.now(),timer;
const pollDelay=()=>backend.mode!=='supabase'||state.call?3000:document.hidden?45000:Date.now()-lastInput>300000?20000:8000;
function poll(delay=pollDelay()){
  clearTimeout(timer);timer=setTimeout(async()=>{await refresh().catch(e=>notice(e.message));poll();},delay);
}
(async()=>{
  if(!native()){
    $('app').replaceChildren(panel(el('h1','Open Nova Launcher'),el('p','Use the Social panel in Nova Launcher to connect to this service.')));
    return;
  }
  try{
    backend=await bridge('config')||{mode:'legacy'};
    if(backend.compact){compact=true;document.body.classList.add('compact');}
    state.token=native()?(await bridge('readSession')).token||'':sessionStorage.getItem('novaSession')||'';
    if(state.token)await refresh();else renderLogin();
  }catch(e){notice(e.message);renderLogin();}
  poll();
  document.addEventListener('visibilitychange',()=>{if(!document.hidden)poll(0);});
  for(const type of ['pointerdown','pointermove','keydown'])document.addEventListener(type,()=>{
    const idle=pollDelay()===20000;lastInput=Date.now();if(idle)poll(0);
  },{passive:true});
})();
