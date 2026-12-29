'use strict';
const $=id=>document.getElementById(id);
const native=()=>window.webkit?.messageHandlers?.nova;
let backend={};
const state={token:'',me:null,sync:null,room:null,people:[],peopleAt:0,search:'',pictures:new Map(),read:null,cursor:0,
  view:null,messages:[],drafts:new Map(),call:null,pc:null,stream:null,ice:null,pending:[],busy:false,voiceReady:false};
function el(tag,txt,cls){const n=document.createElement(tag);if(txt!==undefined&&txt!==null)n.textContent=txt;if(cls)n.className=cls;return n;}
function button(label,fn,cls){const b=el('button',label,cls);b.type='button';b.onclick=()=>Promise.resolve().then(fn).catch(err=>notice(err.message));return b;}
function row(...items){const n=el('div',null,'row');n.append(...items.filter(Boolean));return n;}
function stack(...items){const n=el('div',null,'stack');n.append(...items.filter(Boolean));return n;}
function panel(...items){const n=stack(...items);n.classList.add('panel');return n;}
function notice(t){$('notice').textContent=t||'';}
async function bridge(action,extra={}){return native()?await native().postMessage({action,...extra}):null;}
const sessionHeader=()=>({'x-nova-session':state.token});
async function api(path,body,auth=true){
  const headers={apikey:backend.key};if(auth&&state.token)Object.assign(headers,sessionHeader());
  if(body!==undefined)headers['Content-Type']='application/json';
  const r=await fetch(backend.base+path,{method:body===undefined?'GET':'POST',headers,body:body===undefined?undefined:JSON.stringify(body),cache:'no-store'})
    .catch(()=>{throw Error('Could not reach Nova Social. Check your internet connection and try again.');});
  const data=await r.json().catch(()=>({}));if(!r.ok){if(r.status===401&&auth){await clearSession();renderLogin();}throw Error(data.error||data.message||'Request failed.');}return data;
}
async function saveSession(t){state.token=t;await bridge('saveSession',{token:t});}
async function clearSession(){Object.assign(state,{token:'',me:null,sync:null,room:null,people:[],peopleAt:0,search:'',read:null,cursor:0,view:null,messages:[],loaded:null});
  state.drafts.clear();await bridge('saveSession',{token:''});closePeer();}
function avatar(p){const fallback=el('div',String(p?.display||p?.username||'?').slice(0,1).toUpperCase(),'avatar');
  const picture=state.pictures.get(p?.roblox);if(!picture)return fallback;
  try{const u=new URL(picture);if(u.protocol!=='https:'||u.hostname!=='tr.rbxcdn.com')return fallback;
    const img=el('img',null,'avatar');img.alt='';img.src=u.href;img.onerror=()=>img.replaceWith(fallback);return img;}catch{return fallback;}}
function person(p,fn){const b=button('',fn,'person'),name=stack(el('strong',p.display||p.username),el('small','@'+p.username+(p.online?' · online':'')));
  name.classList.add('grow');b.append(avatar(p),name);return b;}
// Nova asks Roblox for avatar pictures, because Roblox's picture links expire.
async function loadPictures(){
  const everyone=[state.me,...state.people,...state.sync.friends,...state.sync.requests,...state.sync.rooms.flatMap(r=>r.people)];
  const ids=[...new Set(everyone.map(p=>p?.roblox))].filter(id=>id&&!state.pictures.has(id)).slice(0,100);
  if(!ids.length)return;
  for(const id of ids)state.pictures.set(id,'');
  const found=await bridge('avatars',{ids}).catch(()=>({}));
  for(const [id,url] of Object.entries(found||{}))state.pictures.set(id,url);
}
function login(){
  const name=el('input');name.placeholder='Your Roblox username or ID';name.maxLength=21;name.autocomplete='off';name.spellcheck=false;
  const join=button('Start chatting',async()=>{
    join.disabled=true;notice('Finding your Roblox avatar…');
    try{await saveSession((await api('/api/auth/join',{name:name.value},false)).token);notice('');await refresh();render();}
    finally{join.disabled=false;}
  },'primary');
  name.onkeydown=e=>{if(e.key==='Enter')join.click();};
  return panel(el('h1','Nova Chat'),el('p','Type your Roblox username or ID. Nova finds your avatar, and that is your profile. No password or sign-in.','muted'),name,join,
    el('small','Everyone using Nova Chat can see your name and message you. Names are not checked, so someone could be using a name that is not theirs. Never share passwords or where you live.'),
    el('small','The person who runs Nova Chat can read messages and reports. Signing out deletes your chat profile and messages.'));
}
function renderLogin(){$('account').replaceChildren();$('callbar').replaceChildren();callSignature='';$('app').replaceChildren(login());}
async function logout(){if(!confirm('Sign out? This deletes your chat profile and your messages.'))return;if(state.call)await endCall();try{await api('/api/logout',{});}finally{await clearSession();renderLogin();notice('Signed out.');}}
async function openChat(p){const have=state.sync.rooms.find(r=>r.kind==='dm'&&r.people.some(x=>x.id===p.id));
  if(have)await showRoom(have.id);else await openRoom([p.id],'dm');}
async function showRoom(id){state.room=id;state.view=null;await loadMessages();state.read.set(id,roomLast(id));render();}
async function openRoom(ids,kind,name){const r=await api('/api/room/create',{ids,kind,name});state.room=r.id;state.view=null;await refresh();render();}
async function respondFriend(id,accept){await api('/api/friend/respond',{id,accept});await refresh();}
function personActions(p){
  const isFriend=state.sync.friends.some(f=>f.id===p.id),asked=state.sync.requests.some(f=>f.id===p.id);
  return row(asked?button('Accept friend',()=>respondFriend(p.id,true)):
      button(isFriend?'Remove friend':'Add friend',async()=>{
        if(!isFriend){await api('/api/friend/request',{id:p.id});notice('Friend request sent.');return;}
        if(!confirm('Remove this friend? This also deletes your chat with them.'))return;
        await api('/api/friend/remove',{id:p.id});state.room=null;await refresh();render();}),
    p.voice&&state.me.voice&&state.sync.voiceAvailable?button('Call',()=>startCall(p.id)):null,
    button('Report',async()=>{const reason=prompt('What happened? Their recent messages to you are sent with the report.');
      if(reason){await api('/api/report',{id:p.id,reason});notice('Report sent.');}}),
    button('Block',async()=>{if(!confirm('Block @'+p.username+'? You will not see each other any more.'))return;
      await api('/api/block',{id:p.id});state.room=null;state.peopleAt=0;await refresh();render();},'danger'));
}
async function invitePrompt(){
  let preset='';try{preset=(await bridge('context')).invite||'';}catch{}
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
let searching;
async function loadPeople(){
  const name=state.search.trim();state.peopleAt=Date.now();
  for(const [id,url] of state.pictures)if(!url)state.pictures.delete(id); // Roblox may still have been making it.
  const {people}=await api('/api/people',{name});if(name===state.search.trim())state.people=people;
  await loadPictures();
}
function render(){
  // Keep the cursor in the search box while its results change.
  const typing=document.activeElement?.id==='search'?document.activeElement.selectionStart:null;
  if(!state.me||!state.sync){renderLogin();return;}
  $('account').replaceChildren(row(avatar(state.me),stack(el('strong',state.me.display),el('small','@'+state.me.username)),button('Sign out',logout)));
  const side=stack();side.classList.add('sidebar');
  const input=el('input');input.placeholder='Find someone';input.value=state.search;input.maxLength=21;input.spellcheck=false;input.id='search';
  input.oninput=()=>{state.search=input.value;clearTimeout(searching);searching=setTimeout(()=>loadPeople().then(render).catch(x=>notice(x.message)),350);};
  side.append(input);
  for(const i of state.sync.invites||[])side.append(panel(el('small','Game invite · @'+i.username),row(
    button('Open invite',async()=>{const r=await api('/api/invite/respond',{id:i.id,accept:true});if(r.link)await openInvite(r.link);await refresh();}),
    button('Dismiss',async()=>{await api('/api/invite/respond',{id:i.id,accept:false});await refresh();}))));
  for(const p of state.sync.requests)side.append(panel(el('small','Friend request · @'+p.username),
    row(button('Accept',()=>respondFriend(p.id,true)),button('Decline',()=>respondFriend(p.id,false)))));
  const chats=state.sync.rooms.filter(r=>r.kind!=='dm'||r.last||r.id===state.room);
  if(chats.length)side.append(el('h3','Chats'));
  for(const r of chats){
    if(r.status==='pending'){
      side.append(panel(el('small','Group invitation · '+r.name),row(
        button('Join',async()=>{await api('/api/room/respond',{room:r.id,accept:true});await refresh();}),
        button('Decline',async()=>{await api('/api/room/respond',{room:r.id,accept:false});await refresh();}))));continue;
    }
    const other=r.kind==='dm'&&r.people.find(p=>p.id!==state.me.id),open=()=>showRoom(r.id);
    const b=other?person(other,open):button(r.name,open,'room');
    if(state.room===r.id)b.classList.add('selected');
    else if(r.last&&state.read.get(r.id)!==r.last)b.append(el('span','New','badge'));
    side.append(b);
  }
  const friend=new Set(state.sync.friends.map(p=>p.id));
  if(friend.size)side.append(el('h3','Friends'));
  for(const p of state.sync.friends)side.append(person(p,()=>openChat(p)));
  // A search shows every match. Otherwise leave out people already listed above.
  const searched=state.search.trim(),listed=new Set([...friend,...chats.flatMap(r=>r.kind==='dm'?r.people.map(p=>p.id):[])]);
  const others=state.people.filter(p=>searched||!listed.has(p.id));
  if(searched||others.length||!listed.size)side.append(el('h3',searched?'Found':'People'));
  for(const p of others)side.append(person(p,()=>openChat(p)));
  if(!others.length&&(searched||!listed.size))side.append(el('small',searched?'Nobody here has a name starting with that.':'Nobody else is here yet.'));
  if(state.sync.friends.length)side.append(button('Create group',groupForm));
  if(state.sync.blocks?.length){
    side.append(el('h3','Blocked accounts'));
    for(const p of state.sync.blocks)side.append(row(el('small','@'+p.username),button('Unblock',async()=>{
      await api('/api/unblock',{id:p.id});await refresh();
    })));
  }
  const content=stack();
  if(state.view==='group')content.append(groupFormView());
  else if(state.room){
    const room=state.sync.rooms.find(r=>r.id===state.room);
    if(!room){state.room=null;content.append(el('p','Conversation unavailable.','muted'));}
    else{
      const other=room.kind==='dm'?room.people.find(p=>p.id!==state.me.id):null;
      content.append(row(other?avatar(other):null,el('h2',other?.display||room.name),other?el('small','@'+other.username):null,
        button('Invite to server',invitePrompt)));
      if(other)content.append(personActions(other));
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
  }else content.append(panel(el('h2','Nova Chat'),el('p','Click someone to start a private chat.','muted'),
      el('small','Names are not checked, so be careful who you trust. You can block or report anyone from the chat.')));
  const layout=el('div',null,'layout');layout.append(side,panel(content));$('app').replaceChildren(layout);
  if(typing!==null){const box=$('search');box.focus();box.setSelectionRange(typing,typing);}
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
function groupForm(){state.view='group';render();}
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
async function openInvite(url){await bridge('openInvite',{url});}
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
  while(state.busy)await new Promise(done=>setTimeout(done,50));
  if(!state.token)return;state.busy=true;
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
    const last=roomLast(state.room);
    if(state.room&&(state.loaded?.room!==state.room||state.loaded.last!==last))await loadMessages();
    // Whatever was there when Nova opened counts as read.
    state.read||=new Map(sync.rooms.map(r=>[r.id,r.last]));
    if(state.room)state.read.set(state.room,last);
    if(Date.now()-state.peopleAt>60000)await loadPeople();else await loadPictures();
    renderCallBar();
    if(backend.profile){const p=sync.friends.find(p=>p.id===backend.profile);backend.profile='';if(p){state.busy=false;await openChat(p);return;}}
    // Avoid replacing an active message draft during polling.
    const focused=document.activeElement;
    if(focused?.tagName==='TEXTAREA'&&$('messages'))drawMessages();
    if(!state.view && (!focused||!['INPUT','TEXTAREA','SELECT'].includes(focused.tagName))){
      const old=$('messages'),atBottom=!old||old.scrollHeight-old.scrollTop-old.clientHeight<30;
      render();const box=$('messages');if(box&&atBottom)box.scrollTop=box.scrollHeight;
    }
  }finally{state.busy=false;}
}
window.addEventListener('beforeunload',()=>{if(state.call&&state.token)fetch(backend.base+'/api/call/end',{method:'POST',
  headers:{'Content-Type':'application/json',...sessionHeader(),apikey:backend.key},body:JSON.stringify({id:state.call.id}),keepalive:true}).catch(()=>{});closePeer();});
// Supabase's free plan allows 500,000 calls a month, so check less often when nobody is looking.
// A call rings for a minute, so stay under that.
let lastInput=Date.now(),timer;
const pollDelay=()=>state.call?3000:document.hidden?45000:Date.now()-lastInput>300000?20000:8000;
function poll(delay=pollDelay()){
  clearTimeout(timer);timer=setTimeout(async()=>{await refresh().catch(e=>notice(e.message));poll();},delay);
}
(async()=>{
  if(!native()){
    $('app').replaceChildren(panel(el('h1','Open Nova Launcher'),el('p','Use the Social panel in Nova Launcher to connect to this service.')));
    return;
  }
  try{
    backend=await bridge('config');
    if(backend.compact)document.body.classList.add('compact');
    state.token=(await bridge('readSession')).token||'';
    if(state.token)await refresh();else renderLogin();
  }catch(e){notice(e.message);renderLogin();}
  poll();
  document.addEventListener('visibilitychange',()=>{if(!document.hidden)poll(0);});
  for(const type of ['pointerdown','pointermove','keydown'])document.addEventListener(type,()=>{
    const idle=pollDelay()===20000;lastInput=Date.now();if(idle)poll(0);
  },{passive:true});
})();
