'use strict';
const $=id=>document.getElementById(id);
const native=()=>window.webkit?.messageHandlers?.nova;
let backend={};
const GLOBAL='00000000-0000-4000-8000-000000000001';
const state={token:'',me:null,sync:null,room:GLOBAL,open:null,people:[],peopleAt:0,search:'',pictures:new Map(),read:null,cursor:0,
  view:null,list:true,menu:false,drafts:new Map(),call:null,joining:false,ignored:new Set(),busy:false};
// The chat on the game is small, so it shows the list or one chat, never both.
const small=()=>!!backend.compact,listed=()=>small()&&state.list;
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
  const data=await r.json().catch(()=>({}));if(!r.ok){if(r.status===401&&auth){await clearSession();renderLogin();}throw Object.assign(Error(data.error||data.message||'Request failed.'),{status:r.status});}return data;
}
async function saveSession(t){state.token=t;await bridge('saveSession',{token:t});}
async function clearSession(){Object.assign(state,{token:'',me:null,sync:null,room:GLOBAL,open:null,people:[],peopleAt:0,search:'',read:null,cursor:0,view:null,list:true,menu:false});
  backend.read=null;state.drafts.clear();closeCall();await bridge('saveSession',{token:''});}
function avatar(p){const fallback=el('div',String(p?.display||p?.username||'?').slice(0,1).toUpperCase(),'avatar');
  const picture=state.pictures.get(p?.roblox);if(!picture)return fallback;
  try{const u=new URL(picture);if(u.protocol!=='https:'||u.hostname!=='tr.rbxcdn.com')return fallback;
    const img=el('img',null,'avatar');img.alt='';img.src=u.href;img.onerror=()=>img.replaceWith(fallback);return img;}catch{return fallback;}}
function entry(p,title,sub,fn){const b=button('',fn,'person'),name=stack(el('strong',title),el('small',sub));
  name.classList.add('grow');b.append(avatar(p),name);return b;}
const person=(p,fn)=>entry(p,p.display||p.username,'@'+p.username+(p.online?' · online':''),fn);
// Goes into the public server someone is in.
const joinButton=p=>button('Join',async()=>{await bridge('joinServer',p.playing);notice('Joining '+(p.display||p.username)+' in '+p.playing.game+'…');},'primary');
function player(p){const r=row(entry(p,p.display||p.username,p.playing.game,()=>openChat(p)),joinButton(p));r.classList.add('player');return r;}
// Whether people here can join you. Nova keeps the setting. Older versions of Nova don't have it.
function shareLine(){
  const on=backend.share,flip=button(on?'Turn off':'Turn on',async()=>{await bridge('share',{on:!on});backend.share=!on;render();});
  const line=row(el('small',on?'Everyone here can see your game and join your public server.':"Nobody can see your game or join you from here.",'grow'),flip);line.classList.add('share');return line;
}
// Someone's picture and name on what they wrote. Clicking it opens a private chat with them.
function who(p){
  const mine=!p||p.id===state.me.id,n=mine?el('div',null,'who'):button('',()=>openChat(p),'who');
  if(!mine)n.title='Chat privately with @'+p.username;
  n.append(avatar(p),el('strong',p?.display||'Nova user'));if(p)n.append(el('small','@'+p.username+(mine?' · you':'')));return n;
}
const roomOf=id=>state.sync&&[state.sync.global,...state.sync.rooms].find(r=>r.id===id);
const me=()=>row(avatar(state.me),stack(el('strong',state.me.display),el('small','@'+state.me.username)),button('Sign out',logout));
const others=r=>r.people.filter(p=>p.id!==state.me.id);
const title=r=>r.kind==='dm'&&others(r)[0]?.display||r.name;
const names=people=>people.map(p=>p.display||p.username).join(', ');
// Nova asks Roblox for avatar pictures, because Roblox's picture links expire.
async function loadPictures(){
  const everyone=[state.me,...state.people,...state.sync.friends,...state.sync.requests,...state.sync.rooms.flatMap(r=>r.people),...(state.open?.people||[])];
  const ids=[...new Set(everyone.map(p=>p?.roblox))].filter(id=>id&&!state.pictures.has(id)).slice(0,100);
  if(!ids.length)return;
  for(const id of ids)state.pictures.set(id,'');
  const found=await bridge('avatars',{ids}).catch(()=>({}));
  for(const [id,url] of Object.entries(found||{}))state.pictures.set(id,url);
}
// Nova holds on to the code while you go and edit your bio.
async function setClaim(claim){state.claim=claim;await bridge('saveClaim',{claim:claim?JSON.stringify(claim):''});}
function codePanel(){
  const {username,code,ticket}=state.claim,box=el('input',null,'code'),steps=el('ol');
  box.value=code;box.readOnly=true;box.setAttribute('aria-label','Your code');box.onfocus=()=>box.select();
  for(const step of ['Copy the code.','On Roblox, open your profile, edit your bio, paste the code and save.','Come back here and press Check.'])steps.append(el('li',step));
  const check=button('Check',async()=>{
    check.disabled=true;notice('Checking your Roblox bio…');
    try{await saveSession((await api('/api/auth/check',{ticket},false)).token);}
    catch(e){if(e.status===410){await setClaim(null);renderLogin();}throw e;}
    finally{check.disabled=false;}
    await setClaim(null);await refresh();render();notice('Verified! You can take the code out of your bio now.');
  },'primary');
  return panel(el('h1','Put this code in your Roblox bio'),el('p','This shows that @'+username+' is really you.','muted'),box,
    row(button('Copy code',()=>{box.select();notice(document.execCommand('copy')?'Copied.':'Copy the code from the box.');}),check,
      button('Use another name',async()=>{await setClaim(null);notice('');renderLogin();})),steps,
    el('small',"Everyone has to be able to see your bio while Nova checks it. If the check can't see it, change that in Roblox's privacy settings."));
}
function login(){
  if(state.claim)return codePanel();
  const name=el('input');name.placeholder='Your Roblox username or ID';name.maxLength=21;name.autocomplete='off';name.spellcheck=false;
  const join=button('Get my code',async()=>{
    join.disabled=true;notice('Finding you on Roblox…');
    try{await setClaim(await api('/api/auth/start',{name:name.value},false));notice('');renderLogin();}
    finally{join.disabled=false;}
  },'primary');
  name.onkeydown=e=>{if(e.key==='Enter')join.click();};
  return panel(el('h1','Nova Chat'),el('p','Type your Roblox username or ID. Nova gives you a code to put in your Roblox bio, to check the account is yours. No password needed.','muted'),name,join,
    el('small','Everyone using Nova Chat can see your name and message you. Never share passwords or where you live.'),
    el('small','The person who runs Nova Chat can read messages and reports. Signing out deletes your chat profile and messages.'));
}
function renderLogin(){$('account').replaceChildren();$('callbar').replaceChildren();callSignature='';$('app').replaceChildren(login());}
async function logout(){if(!confirm('Sign out? This deletes your chat profile and your messages.'))return;closeCall();try{await api('/api/logout',{});}finally{await clearSession();renderLogin();notice('Signed out.');}}
async function openChat(p){
  const have=state.sync.rooms.find(r=>r.kind==='dm'&&r.people.some(x=>x.id===p.id));
  if(have)await showRoom(have.id);else await openRoom([p.id],'dm');}
function goto(id,list=false){Object.assign(state,{room:id,view:null,menu:false,list});}
async function showRoom(id){goto(id);await loadMessages();render();}
async function openRoom(ids,kind,name){const r=await api('/api/room/create',{ids,kind,name});notice('');goto(r.id);await refresh();render();}
async function respondFriend(id,accept){await api('/api/friend/respond',{id,accept});await refresh();}
function personActions(p){
  const isFriend=state.sync.friends.some(f=>f.id===p.id),asked=state.sync.requests.some(f=>f.id===p.id);
  return row(asked?button('Accept friend',()=>respondFriend(p.id,true)):
      button(isFriend?'Remove friend':'Add friend',async()=>{
        if(!isFriend){await api('/api/friend/request',{id:p.id});notice('Friend request sent.');return;}
        if(!confirm('Remove this friend? This also deletes your chat with them.'))return;
        await api('/api/friend/remove',{id:p.id});goto(GLOBAL,true);await refresh();render();}),
    button('Report',async()=>{const reason=prompt('What happened? Their recent messages are sent with the report.');
      if(reason){await api('/api/report',{id:p.id,reason});notice('Report sent.');}}),
    button('Block',async()=>{if(!confirm('Block @'+p.username+'? You will not see each other any more.'))return;
      await api('/api/block',{id:p.id});goto(GLOBAL,true);state.peopleAt=0;await refresh();render();},'danger'));
}
async function invitePrompt(){
  let preset='',game='';try{({invite:preset='',game=''}=await bridge('context'));}catch{}
  const link=prompt(game?`Invite to ${game}. Press OK, or paste another link:`:'Roblox game or server link to share:',preset);if(!link)return;
  await api('/api/message',{room:state.room,text:game&&link===preset?'Game invite · '+game:'Game invite',invite:link});await loadMessages();render();notice('Invite sent.');
}
async function loadMessages(){const room=state.room,open=await api('/api/messages',{room});
  state.read?.set(room,open.last);if(room===state.room)state.open=open;report();}
// The chat on screen counts as read.
const looking=()=>!state.view&&!listed()&&!hidden();
// Tells Nova what's new, for the number on its icon and its notifications. Nova only asks the server by itself when this page doesn't.
function report(){
  if(!state.sync||!state.me)return;
  const open=looking()&&state.open?.room===state.room?state.open:null;
  bridge('rooms',{me:state.me.id,rooms:[state.sync.global,...state.sync.rooms].map(({id,kind,name,last})=>({id,kind,name,last:last||''})),
    seen:open?{room:open.room,id:open.last||'',at:open.messages.at(-1)?.created||''}:null}).catch(()=>{});
}
const roomLast=id=>roomOf(id)?.last;
let callSignature='';
function renderCallBar(){
  const live=(state.sync?.rooms||[]).filter(r=>r.call.length),me=state.me?.id;
  for(const id of state.ignored)if(!live.some(r=>r.id===id))state.ignored.delete(id);
  const sig=JSON.stringify([live.map(r=>[r.id,r.call]),state.call?.room,state.call?.muted,[...state.ignored],state.sync?.voiceAvailable]);
  if(sig===callSignature)return;callSignature=sig;
  const inCall=r=>names(r.people.filter(p=>p.id!==me&&r.call.includes(p.id))),content=stack();
  for(const r of live){
    if(!state.sync.voiceAvailable||r.call.includes(me)||state.ignored.has(r.id))continue;
    content.append(panel(el('strong',r.kind==='dm'?inCall(r)+' is calling you':'Call in '+r.name+': '+inCall(r)),
      row(button('Join call',()=>joinCall(r.id),'primary'),button('Ignore',()=>{state.ignored.add(r.id);renderCallBar();}))));
  }
  const mine=state.call&&roomOf(state.call.room);
  if(mine)content.append(panel(el('strong','In a call: '+title(mine)),el('small',inCall(mine)?'With '+inCall(mine):'Waiting for someone to join.'),
    row(button(state.call.muted?'Unmute':'Mute',()=>{const c=state.call;c.muted=!c.muted;for(const t of c.stream.getAudioTracks())t.enabled=!c.muted;renderCallBar();}),
      button('Leave call',leaveCall,'danger')),el('small','Stay on this page while you talk. Opening another Nova page leaves the call.')));
  $('callbar').replaceChildren(...(content.childElementCount?[content]:[]));
}
let searching;
async function loadPeople(){
  const name=state.search.trim();state.peopleAt=Date.now();
  for(const [id,url] of state.pictures)if(!url)state.pictures.delete(id); // Roblox may still have been making it.
  const {people}=await api('/api/people',{name});if(name===state.search.trim())state.people=people;
  await loadPictures();
}
function sidebar(){
  const side=stack();side.classList.add('sidebar');
  const input=el('input');input.placeholder='Find someone';input.value=state.search;input.maxLength=21;input.spellcheck=false;input.id='search';
  input.oninput=()=>{state.search=input.value;clearTimeout(searching);searching=setTimeout(()=>loadPeople().then(render).catch(x=>notice(x.message)),350);};
  side.append(input);
  const chat=(r,b)=>{
    if(state.room===r.id&&!state.view&&!small())b.classList.add('selected');
    else if(r.call.length)b.append(el('span','In call','badge'));
    else if(r.last&&state.read.get(r.id)!==r.last)b.append(el('span','New','badge'));
    side.append(b);
  };
  const g=state.sync.global;chat(g,entry({display:g.name},g.name,'Everyone in Nova Chat',()=>showRoom(g.id)));
  const players=backend.share===undefined?[]:state.people.filter(p=>p.playing);
  if(backend.share!==undefined)side.append(el('h3','Playing now'),...players.map(player),...(players.length?[]:[el('small','Nobody is in a public server right now.')]),shareLine());
  for(const i of state.sync.invites||[])side.append(panel(el('small','Game invite · @'+i.username),row(
    button('Open invite',async()=>{const r=await api('/api/invite/respond',{id:i.id,accept:true});if(r.link)await openInvite(r.link);await refresh();}),
    button('Dismiss',async()=>{await api('/api/invite/respond',{id:i.id,accept:false});await refresh();}))));
  for(const p of state.sync.requests)side.append(panel(el('small','Friend request · @'+p.username),
    row(button('Accept',()=>respondFriend(p.id,true)),button('Decline',()=>respondFriend(p.id,false)))));
  const chats=state.sync.rooms.filter(r=>r.kind!=='dm'||r.last||r.call.length||r.id===state.room);
  const group=button('New group',()=>groupForm());
  if(small())side.append(row(el('h3','Chats','grow'),group));else if(chats.length)side.append(el('h3','Chats'));
  for(const r of chats){
    if(r.status==='pending'){
      side.append(panel(el('small','Group invitation · '+r.name+' · with '+names(r.people)),row(
        button('Join',async()=>{await api('/api/room/respond',{room:r.id,accept:true});await refresh();await showRoom(r.id);}),
        button('Decline',async()=>{await api('/api/room/respond',{room:r.id,accept:false});await refresh();}))));continue;
    }
    const open=()=>showRoom(r.id),other=r.kind==='dm'&&others(r)[0];
    chat(r,other?person(other,open):entry({display:r.name},r.name,names(others(r))||'Nobody has joined yet',open));
  }
  if(!small())side.append(group);
  const friend=new Set(state.sync.friends.map(p=>p.id));
  if(friend.size)side.append(el('h3','Friends'));
  for(const p of state.sync.friends)side.append(person(p,()=>openChat(p)));
  // A search shows every match. Otherwise leave out people already listed above.
  const searched=state.search.trim(),known=new Set([...friend,...players.map(p=>p.id),...chats.flatMap(r=>r.kind==='dm'?r.people.map(p=>p.id):[])]);
  const found=state.people.filter(p=>searched||!known.has(p.id));
  if(searched||found.length||!known.size)side.append(el('h3',searched?'Found':'People'));
  for(const p of found)side.append(person(p,()=>openChat(p)));
  if(!found.length&&(searched||!known.size))side.append(el('small',searched?'Nobody here has a name starting with that.':'Nobody else is here yet.'));
  if(state.sync.blocks?.length){
    side.append(el('h3','Blocked accounts'));
    for(const p of state.sync.blocks)side.append(row(el('small','@'+p.username),button('Unblock',async()=>{
      await api('/api/unblock',{id:p.id});await refresh();
    })));
  }
  if(small()){const mine=me();mine.classList.add('me');side.append(mine);}
  return side;
}
function chatView(room){
  const content=stack(),other=room.kind==='dm'?others(room)[0]:null;
  const call=room.kind!=='global'&&state.sync.voiceAvailable&&state.call?.room!==room.id?button(room.call.length?'Join call':'Call',()=>joinCall(room.id),'primary'):null;
  const there=other&&backend.share!==undefined&&state.people.find(p=>p.id===other.id&&p.playing);
  const tools=[there?joinButton(there):null,button('Invite to server',invitePrompt),
    other?button('Make a group',()=>groupForm(other.id)):null,
    room.kind==='group'?button('Leave group',async()=>{if(!confirm('Leave '+room.name+'?'))return;
      if(state.call?.room===room.id)closeCall();
      await api('/api/room/leave',{room:room.id});goto(GLOBAL,true);await refresh();render();},'danger'):null];
  const about=[other?personActions(other):null,room.kind==='group'?row(...others(room).map(who)):null,
    room.kind==='global'?el('small','Everyone here can read this. Click a name to chat privately, or to block or report them. Never share passwords or where you live.'):null];
  if(small()){
    const back=button('‹',()=>{state.list=true;state.menu=false;render();},'icon'),more=button('⋯',()=>{state.menu=!state.menu;render();},'icon');
    back.setAttribute('aria-label','Back to all chats');more.setAttribute('aria-label','More');more.setAttribute('aria-expanded',state.menu);
    const name=stack(el('strong',title(room)),el('small',other?'@'+other.username+(other.online?' · online':''):room.kind==='group'?names(others(room))||'Nobody has joined yet':'Everyone in Nova Chat'));
    name.classList.add('grow');const top=row(back,avatar(other||{display:room.name}),name,call,more);top.classList.add('top');content.append(top);
    if(state.menu){const menu=panel(row(...tools),...about);menu.classList.add('menu');menu.onclick=e=>{if(e.target.closest('button')){state.menu=false;menu.remove();}};content.append(menu);}
  }else content.append(...[row(other?avatar(other):null,el('h2',title(room)),other?el('small','@'+other.username):null,call,...tools),...about].filter(Boolean));
  const box=el('div',null,'messages');box.id='messages';fillMessages(box);
  const text=el('textarea');text.placeholder='Message '+title(room);text.setAttribute('aria-label',text.placeholder);text.maxLength=500;text.rows=small()?1:2;
  text.value=state.drafts.get(room.id)||'';text.oninput=()=>state.drafts.set(room.id,text.value);
  const send=async()=>{const words=text.value;if(!words.trim())return;await api('/api/message',{room:room.id,text:words});
    if(text.value===words){text.value='';state.drafts.delete(room.id);}await loadMessages();drawMessages(true);};
  text.onkeydown=e=>{if(e.key==='Enter'&&!e.shiftKey&&!e.isComposing){e.preventDefault();send().catch(x=>notice(x.message));}};
  const go=button(small()?'↑':'Send',send,'primary');go.setAttribute('aria-label','Send');
  if(small()){const write=row(text,go);write.classList.add('write');content.append(box,write);}else content.append(box,text,go);
  return content;
}
const atBottom=box=>box.scrollHeight-box.scrollTop-box.clientHeight<30;
let drawn;
function render(){
  if(!state.me||!state.sync){renderLogin();return;}
  // Keep the cursor in the search box while its results change.
  const typing=document.activeElement?.id==='search'?document.activeElement.selectionStart:null;
  const scrolled=document.querySelector('.sidebar')?.scrollTop||0;
  const old=$('messages'),place=old&&drawn===state.room&&!atBottom(old)?old.scrollTop:null;
  $('account').replaceChildren(me());
  if(!roomOf(state.room)){goto(GLOBAL,true);state.open=null;loadMessages().then(()=>drawMessages(true)).catch(x=>notice(x.message));}
  const layout=el('div',null,small()?state.list?'layout list':'layout one':'layout');
  layout.append(sidebar(),panel(state.view==='group'?groupFormView():chatView(roomOf(state.room))));$('app').replaceChildren(layout);layout.firstChild.scrollTop=scrolled;
  const box=$('messages');drawn=box&&state.room;if(box)box.scrollTop=place??box.scrollHeight;
  if(typing!==null){const box=$('search');box.focus();box.setSelectionRange(typing,typing);}
}
function fillMessages(box){
  const {messages,people}=state.open?.room===state.room?state.open:{messages:[],people:[]};
  box.replaceChildren(...messages.map((m,i)=>{
    // On the game, your own messages sit on the right, and a name shows once for messages in a row.
    const mine=m.sender===state.me.id,again=!!i&&messages[i-1].sender===m.sender;
    const bubble=el('div',null,'bubble'+(mine?' mine':'')+(again?' again':''));if(!small()||!mine&&!again)bubble.append(who(people.find(p=>p.id===m.sender)));
    bubble.append(el('div',m.body));
    if(m.invite)bubble.append(button('Open Roblox invite',()=>openInvite(m.invite),'primary'));
    return bubble;
  }));
  if(!messages.length)box.append(el('small','No messages yet.'));
}
function drawMessages(down){
  const box=$('messages');if(!box)return;
  const place=down||atBottom(box)?null:box.scrollTop;fillMessages(box);box.scrollTop=place??box.scrollHeight;
}
function groupForm(...ids){state.view='group';state.list=state.menu=false;state.picked=new Set(ids);render();}
function groupFormView(){
  const name=el('input');name.placeholder='Group name';name.maxLength=40;name.setAttribute('aria-label',name.placeholder);
  const box=stack(el('h2','New group'),el('p','Pick at least two people. Your private chats stay as they are, and old messages are not copied. Everyone you pick gets an invitation.','muted'),name);
  const people=[...new Map([...state.sync.rooms.filter(r=>r.kind==='dm').flatMap(others),...state.sync.friends].map(p=>[p.id,p])).values()];
  for(const p of people){
    const check=el('input');check.type='checkbox';check.checked=state.picked.has(p.id);
    check.onchange=()=>check.checked?state.picked.add(p.id):state.picked.delete(p.id);
    const label=el('label',null,'check');label.append(check,avatar(p),el('span',p.display+' @'+p.username));box.append(label);
  }
  if(people.length<2)box.append(el('small','People show up here once you have a private chat with them.'));
  box.append(row(button('Make group',async()=>{const ids=[...state.picked];if(ids.length<2)throw Error('Pick at least two people.');
    if(ids.length>9)throw Error('A group can have you and up to 9 others.');
    await openRoom(ids,'group',name.value.trim()||'Nova group');},'primary'),
    button('Cancel',()=>{goto(state.room,true);render();})));return box;
}
async function openInvite(url){await bridge('openInvite',{url});}
// Each person in a call connects to each other person. Whoever joins offers, and those already there answer.
async function joinCall(room){
  if(state.joining||state.call?.room===room)return;
  if(!navigator.mediaDevices?.getUserMedia||!window.RTCPeerConnection)throw Error('Calls do not work in this window.');
  state.joining=true;let stream;
  try{
    stream=await navigator.mediaDevices.getUserMedia({audio:true}).catch(()=>{
      throw Error('Nova needs your microphone for calls. Turn it on for Nova in System Settings, under Privacy & Security, Microphone.');});
    // A check already on its way would not know about this call yet.
    await idle();state.busy=true;closeCall();
    const {others,ice}=await api('/api/call/join',{room}).finally(()=>{state.busy=false;});
    state.call={room,ice,stream,muted:false,peers:new Map(),at:Date.now()};
    for(const id of others)offer(id).catch(x=>notice(x.message));
  }catch(e){for(const t of stream?.getTracks()||[])t.stop();throw e;}
  finally{state.joining=false;}
  notice('');await refresh();render();poll();
}
function closeCall(){
  const c=state.call;if(!c)return;state.call=null;
  for(const id of c.peers.keys())hangUp(c,id);
  for(const t of c.stream.getTracks())t.stop();
}
async function leaveCall(){closeCall();await api('/api/call/leave',{});await refresh();render();}
function hangUp(c,id){const pc=c.peers.get(id);if(!pc)return;c.peers.delete(id);pc.close();pc.audio.remove();}
function connect(id){
  const c=state.call;hangUp(c,id);
  const pc=new RTCPeerConnection({iceTransportPolicy:'relay',iceServers:[c.ice]});c.peers.set(id,pc);
  pc.audio=el('audio');pc.audio.autoplay=true;$('voices').append(pc.audio);
  for(const t of c.stream.getTracks())pc.addTrack(t,c.stream);
  pc.ontrack=e=>{pc.audio.srcObject=e.streams[0];pc.audio.play().catch(()=>notice('Click anywhere on this page to hear the call.'));};
  pc.onconnectionstatechange=()=>{if(pc.connectionState==='failed'&&c.peers.get(id)===pc)
    notice('Could not connect to '+(names(roomOf(c.room)?.people.filter(p=>p.id===id)||[])||'someone')+'. Leave the call and join it again.');};
  return pc;
}
// Sends the whole connection description at once, when its relay addresses are in it.
async function describe(id,pc,type){
  await pc.setLocalDescription();
  await new Promise(done=>{const check=()=>{if(pc.iceGatheringState==='complete')done();};pc.addEventListener('icegatheringstatechange',check);setTimeout(done,5000);check();});
  if(state.call?.peers.get(id)===pc)await api('/api/call/signal',{id,signal:{type,data:JSON.stringify({key:pc.key,sdp:pc.localDescription.sdp})}});
}
async function offer(id){const pc=connect(id);pc.key=String(Math.random());await describe(id,pc,'offer');}
async function onSignal(id,{type,data}){
  const {key,sdp}=JSON.parse(data);
  if(type==='offer'){const pc=connect(id);pc.key=key;await pc.setRemoteDescription({type,sdp});await describe(id,pc,'answer');return;}
  const pc=state.call.peers.get(id);if(pc?.key===key&&pc.signalingState==='have-local-offer')await pc.setRemoteDescription({type,sdp});
}
async function idle(){while(state.busy)await new Promise(done=>setTimeout(done,50));}
async function refresh(){
  await idle();
  if(!state.token)return;state.busy=true;
  try{
    if(!state.me)state.me=await api('/api/me');
    const have=state.open?.room===state.room?state.open.last:'';
    const sync=await api('/api/sync?since='+state.cursor+'&room='+state.room+'&have='+have+(state.call?'&call=1':''));
    if(!sync.global)throw Error('This chat server needs the newest setup files.');
    state.sync=sync;state.cursor=sync.cursor;
    if(sync.open?.room===state.room)state.open=sync.open;
    if(state.call){
      for(const e of sync.events)if(e.type==='signal')onSignal(e.from,e.signal).catch(x=>notice(x.message));
      const there=roomOf(state.call.room)?.call||[];
      if(!there.includes(state.me.id)){closeCall();notice('Call ended.');}
      else for(const id of state.call.peers.keys())if(!there.includes(id))hangUp(state.call,id);
    }
    // Nova remembers what you've read. The first time, whatever is there counts as read.
    state.read||=new Map(Object.keys(backend.read||{}).length?Object.entries(backend.read):[sync.global,...sync.rooms].map(r=>[r.id,r.last]));
    if(looking())state.read.set(state.room,roomLast(state.room));
    report();
    if(Date.now()-state.peopleAt>60000)await loadPeople();else await loadPictures();
    renderCallBar();
    if(backend.profile){const p=sync.friends.find(p=>p.id===backend.profile),room=roomOf(backend.profile)?.id;backend.profile='';if(p){state.busy=false;await openChat(p);return;}
      if(room){state.busy=false;await showRoom(room);return;}}
    if(state.view)return;
    // Leave the box someone is typing in alone.
    const focused=document.activeElement?.tagName;
    if(focused==='TEXTAREA'&&$('messages')&&roomOf(state.room)){
      const old=document.querySelector('.sidebar'),side=sidebar(),place=old.scrollTop;old.replaceWith(side);side.scrollTop=place;drawMessages();
    }else if(!['INPUT','TEXTAREA','SELECT'].includes(focused))render();
  }finally{state.busy=false;}
}
window.addEventListener('beforeunload',()=>{if(state.call&&state.token)fetch(backend.base+'/api/call/leave',{method:'POST',
  headers:{'Content-Type':'application/json',...sessionHeader(),apikey:backend.key},body:'{}',keepalive:true}).catch(()=>{});closeCall();});
document.addEventListener('click',()=>{for(const pc of state.call?.peers.values()||[])if(pc.audio.paused)pc.audio.play().catch(()=>{});});
// Supabase's free plan allows 500,000 calls a month, so check less often when nobody is looking. While this page is hidden, Nova checks instead.
// In a call, stay well under the 45 seconds after which the server drops someone. Right after joining, connect quickly.
let lastInput=Date.now(),timer;
const hidden=()=>document.hidden||!innerHeight; // The chat on the game has no size while it is closed.
const pollDelay=()=>state.call?(Date.now()-state.call.at<15000?1000:3000):hidden()?600000:Date.now()-lastInput>300000?20000:8000;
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
    state.claim=backend.claim?JSON.parse(backend.claim):null;
    state.token=(await bridge('readSession')).token||'';
    if(state.token)await refresh();else renderLogin();
  }catch(e){notice(e.message);renderLogin();}
  poll();
  let away=hidden();const seen=()=>{const was=away;away=hidden();if(was&&!away)poll(0);};
  document.addEventListener('visibilitychange',seen);window.addEventListener('resize',seen);
  for(const type of ['pointerdown','pointermove','keydown'])document.addEventListener(type,()=>{
    const idle=pollDelay()===20000;lastInput=Date.now();if(idle)poll(0);
  },{passive:true});
})();
