const idOK = x => typeof x === 'string' && /^[1-9][0-9]{0,19}$/.test(x);
const nameOK = x => typeof x === 'string' && /^[A-Za-z0-9_]{1,20}$/.test(x);
const uuidOK = x => typeof x === 'string' && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(x);
const tokenOK = x => typeof x === 'string' && /^[A-Za-z0-9_-]{43}$/.test(x);
const bytes = n => crypto.getRandomValues(new Uint8Array(n));
const hex = b => Array.from(b, x => x.toString(16).padStart(2,'0')).join('');
const token = () => btoa(String.fromCharCode(...bytes(32))).replaceAll('+','-').replaceAll('/','_').replaceAll('=','');
// A random account id, in the same form as the Roblox ids that older accounts use.
const newID = () => String(1000000000000000000n+new DataView(bytes(8).buffer).getBigUint64(0)%9000000000000000000n);
const hash = async s => hex(new Uint8Array(await crypto.subtle.digest('SHA-256',new TextEncoder().encode(s))));
// Everyday words, because Roblox's text filter can hide random letters and numbers in a bio.
export const codeWords=(
  'acorn almond anchor apple arrow autumn badge bagel bakery balloon bamboo basket beach berry bicycle bird blanket blossom boat book bottle bread '+
  'breeze bridge bubble bucket butter button cabin cactus camera candle canoe carpet carrot castle clover comet cookie copper coral cotton crayon crystal '+
  'cupcake daisy desert diamond dolphin dragon drum eagle engine feather field flower forest fountain galaxy garden guitar hammock harbor helmet hill honey '+
  'island jacket jungle kettle kite ladder lantern leaf lemon library lizard lobster marble meadow mirror mitten moon mountain muffin notebook ocean olive '+
  'orange orchid otter paint panda paper parrot pebble pencil piano pillow pirate planet pocket potato puzzle rabbit rainbow river robot rocket sailor '+
  'sandwich shell spoon stone sunset tiger tomato tulip turtle violin waffle window winter wagon walnut willow yogurt zebra').split(' ');
// The code depends on a secret and on the caller's own ticket, so a code read from someone's public bio only works for them.
const bioCode = async (secret,ticket) => {
  const key=await crypto.subtle.importKey('raw',new TextEncoder().encode('nova-bio:'+secret),{name:'HMAC',hash:'SHA-256'},false,['sign']);
  return [...new Uint8Array(await crypto.subtle.sign('HMAC',key,new TextEncoder().encode(ticket)))].slice(0,5).map(b=>codeWords[b%128]).join(' ');
};
class Problem extends Error { constructor(status,message){super(message);this.status=status;} }
const fail = (s,m) => {throw new Problem(s,m);};
export function cleanText(value,max=500){
  if(typeof value!=='string')fail(400,'Enter text.');
  const text=value.normalize('NFKC').replace(/[\u0000-\u0008\u000b-\u001f\u007f-\u009f\u200b-\u200f\u202a-\u202e\u2060-\u206f\ufeff]/g,'').trim();
  if(!text||[...text].length>max)fail(400,'Text is too long or empty.');
  const folded=text.toLowerCase().replace(/[013457@$]/g,c=>({'0':'o','1':'i','3':'e','4':'a','5':'s','7':'t','@':'a','$':'s'}[c]));
  if(/\b(?:https?:|www\.|discord\.gg|t\.me\/)|[\w.+-]+@[\w.-]+\.[a-z]{2,}|\b(?:\d[\s().+-]*){9,}\b/i.test(text) ||
    /\b(?:kill yourself|kys|rape|sexual assault|nudes?|send pics|child porn|doxx?|home address|phone number|racial slur)\b/i.test(folded) ||
    /\b(?:fuck|screw)\s+(?:you|yourself)\b/i.test(folded))
    fail(400,'Please remove harmful language, contact details or links.');
  return text;
}
export function validInvite(value){
  if(typeof value!=='string'||value.length>500)return null;
  try{
    const u=new URL(value);
    if(u.protocol!=='https:'||u.hostname!=='www.roblox.com'||u.port||u.username||u.password||u.hash)return null;
    const m=u.pathname.match(/^\/games\/([1-9][0-9]{0,19})(?:\/[^/]*)?\/?$/);
    if(m){
      const instance=u.searchParams.get('gameInstanceId'), code=u.searchParams.get('privateServerLinkCode');
      if(instance&&!uuidOK(instance)||code&&!/^[A-Za-z0-9_-]{1,100}$/.test(code))return null;
      const out=new URL('https://www.roblox.com/games/'+m[1]);
      if(instance)out.searchParams.set('gameInstanceId',instance);
      if(code)out.searchParams.set('privateServerLinkCode',code);
      return out.href;
    }
    const place=u.searchParams.get('placeId'), instance=u.searchParams.get('gameInstanceId');
    if(u.pathname==='/games/start'&&idOK(place)&&(!instance||uuidOK(instance))){
      const out=new URL('https://www.roblox.com/games/start');out.searchParams.set('placeId',place);
      if(instance)out.searchParams.set('gameInstanceId',instance);return out.href;
    }
    const code=u.searchParams.get('code');
    if(u.pathname==='/share'&&u.searchParams.get('type')==='Server'&&/^[A-Za-z0-9_-]{1,100}$/.test(code||''))
      return 'https://www.roblox.com/share?code='+encodeURIComponent(code)+'&type=Server';
  }catch{}
  return null;
}
async function askRoblox(fetcher,url,init){
  const r=await fetcher(url,{...init,redirect:'error',signal:AbortSignal.timeout(12000)});
  if(r.status===400||r.status===404)return null;
  if(!r.ok)fail(503,'Roblox lookup is unavailable. Try again later.');
  return r.json();
}
async function findRoblox(text,fetcher){
  const ask=(url,init)=>askRoblox(fetcher,url,init);
  let p=idOK(text)?await ask('https://users.roblox.com/v1/users/'+text):null;
  if(!p||p.isBanned)p=nameOK(text)?(await ask('https://users.roblox.com/v1/usernames/users',{method:'POST',headers:{'Content-Type':'application/json'},
    body:JSON.stringify({usernames:[text],excludeBannedUsers:true})}))?.data?.[0]:null;
  if(!p||!idOK(String(p.id))||!nameOK(p.name))fail(404,'No Roblox account has that username or ID.');
  return {roblox:String(p.id),username:p.name};
}
// Roblox only shows bios to services with a Roblox key, and only when the player lets everyone see theirs.
async function readBio(roblox,key,fetcher){
  const p=await askRoblox(fetcher,'https://apis.roblox.com/cloud/v2/users/'+roblox,{headers:{'x-api-key':key}});
  if(!p||!nameOK(p.name))fail(404,'No Roblox account has that username or ID.');
  return {username:p.name,display:String(p.displayName||p.name).slice(0,50),bio:typeof p.about==='string'?p.about:''};
}
const globalRoom='00000000-0000-4000-8000-000000000001';
// Calls only go through a relay, because a direct call shows each player the other's internet address.
const hasRelay=env=>!!(env.TURN_URLS&&(env.TURN_SHARED_SECRET||env.TURN_USERNAME&&env.TURN_PASSWORD));
async function relay(env,id){
  const urls=env.TURN_URLS.split(',').map(x=>x.trim()).filter(x=>/^turns?:[^\s]+$/.test(x));
  if(!urls.length)fail(503,'Voice relay is not configured.');
  if(!env.TURN_SHARED_SECRET)return {urls,username:env.TURN_USERNAME,credential:env.TURN_PASSWORD};
  const username=(Math.floor(Date.now()/1000)+4*3600)+':'+id;
  const key=await crypto.subtle.importKey('raw',new TextEncoder().encode(env.TURN_SHARED_SECRET),{name:'HMAC',hash:'SHA-1'},false,['sign']);
  const sig=await crypto.subtle.sign('HMAC',key,new TextEncoder().encode(username));
  return {urls,username,credential:btoa(String.fromCharCode(...new Uint8Array(sig)))};
}
const cors={'Access-Control-Allow-Origin':'*','Access-Control-Allow-Headers':'x-nova-session, apikey, content-type',
  'Access-Control-Allow-Methods':'GET, POST, OPTIONS','Cache-Control':'no-store','Content-Type':'application/json; charset=utf-8',
  'X-Content-Type-Options':'nosniff'};
const response=(status,data)=>new Response(JSON.stringify(data),{status,headers:cors});
export async function handle(req,env,fetcher=fetch){
  try{
    if(req.method==='OPTIONS')return new Response(null,{status:204,headers:cors});
    const key=JSON.parse(env.SUPABASE_SECRET_KEYS||'{}').default||env.SUPABASE_SERVICE_ROLE_KEY;
    if(!env.SUPABASE_URL||!key)fail(503,'Service is not configured.');
    // New secret keys are only accepted as apikey. The older service_role key is a JWT and also needs Authorization.
    const keyHeaders={apikey:key,...(key.startsWith('eyJ')?{Authorization:'Bearer '+key}:{})};
    const call=async(name,args)=>{
      const r=await fetcher(env.SUPABASE_URL+'/rest/v1/rpc/'+name,{method:'POST',
        headers:{...keyHeaders,'Content-Type':'application/json'},
        body:JSON.stringify(args),signal:AbortSignal.timeout(12000)});
      const j=await r.json();
      if(!r.ok){const status=Number(j.details);if(status>=400&&status<=499)fail(status,j.message==='Choose accepted friends.'?"You can't message this person.":j.message||'Request rejected.');
        if(j.code==='22P02')fail(400,'Invalid identifier.');throw Error('Database request failed');}
      return j;
    };
    const rpc=(action,actor,data={})=>call('nova_social',{p_action:action,p_actor:actor,p_data:data});
    const rate=async(key,max,seconds=60)=>rpc('rate',await hash(key),{max,seconds});
    // Cloudflare sets the first header and refuses requests that fake it. x-forwarded-for ends with a proxy everyone shares.
    const ip=(req.headers.get('cf-connecting-ip')||(req.headers.get('x-forwarded-for')||'unknown').split(',').at(-1)).trim();
    await rate('ip:'+ip,2400);
    const url=new URL(req.url), match=url.pathname.match(/\/api\/([a-z/]+)$/);
    if(!match)fail(404,'Not found.');
    const action=match[1];
    const gets=['me','home','sync'];
    if(req.method!==(gets.includes(action)?'GET':'POST'))fail(405,'Method not allowed.');
    let d={};
    if(req.method==='POST'){
      if(!(req.headers.get('content-type')||'').toLowerCase().startsWith('application/json'))fail(415,'JSON required.');
      const reader=req.body?.getReader();let size=0, chunks=[];
      if(!reader)fail(400,'JSON required.');
      while(true){const {value,done}=await reader.read();if(done)break;size+=value.length;if(size>40000){await reader.cancel();fail(413,'Request too large.');}chunks.push(value);}
      const all=new Uint8Array(size);let offset=0;for(const chunk of chunks){all.set(chunk,offset);offset+=chunk.length;}
      try{d=JSON.parse(new TextDecoder().decode(all));}catch{fail(400,'Invalid JSON.');}
      if(!d||typeof d!=='object'||Array.isArray(d))fail(400,'Invalid JSON.');
    }
    if(action==='auth/join')fail(410,'Update Nova to use chat.');
    if(['auth/start','auth/check'].includes(action)&&!env.ROBLOX_API_KEY)fail(503,'Joining is not set up on this server yet.');
    if(action==='auth/start'){
      const name=typeof d.name==='string'?d.name.trim().replace(/^@/,''):'';
      if(!nameOK(name)&&!idOK(name))fail(400,'Enter your Roblox username or ID.');
      await rate('join:'+ip,20,600);
      const {roblox,username}=await findRoblox(name,fetcher), ticket=[Date.now()+30*60000,roblox,token()].join('.');
      return response(200,{ticket,username,code:await bioCode(key,ticket)});
    }
    if(action==='auth/check'){
      const [until,roblox,secret]=String(d.ticket).split('.');
      if(!idOK(until)||!idOK(roblox)||!tokenOK(secret))fail(400,'Get a new code.');
      if(Date.now()>Number(until))fail(410,'That code has expired. Get a new one.');
      await rate('check:'+ip,60,600);
      const {bio,...who}=await readBio(roblox,env.ROBLOX_API_KEY,fetcher);
      if(!bio.trim())fail(400,"Roblox isn't showing your bio. Save the code in it, and set who can see your bio to Everyone in Roblox's privacy settings.");
      if(!(' '+bio.toLowerCase().replace(/[^a-z]+/g,' ')+' ').includes(' '+await bioCode(key,d.ticket)+' '))
        fail(400,'The code is not in your Roblox bio yet. Save your bio, wait a few seconds and press Check again.');
      const session=token();
      await call('nova_signin',{p_data:{...who,roblox,id:newID(),tokenHash:await hash(session)}});
      return response(200,{token:session});
    }
    // Not Authorization: Supabase's gateway treats that header as a JWT.
    const session=req.headers.get('x-nova-session');
    if(!tokenOK(session))fail(401,'Sign in to Nova Social.');
    const tokenHash=await hash(session), {id}=await rpc('auth',tokenHash);
    await rate('user:'+id,180);
    const voiceReady=hasRelay(env);
    const allowed=['me','home','sync','logout','people','playing','friend/request','friend/respond','friend/remove','block','unblock','report',
      'invite/request','invite/respond','room/create','room/respond','room/leave','messages','message','call/join','call/leave','call/signal'];
    if(!allowed.includes(action))fail(404,'Not found.');
    if(action==='logout')d={tokenHash};
    if(action==='sync'){
      const q=url.searchParams,room=q.get('room');
      d={since:Math.max(0,Math.min(Number.MAX_SAFE_INTEGER,Math.floor(Number(q.get('since'))||0))),call:q.get('call')==='1',
        ...(uuidOK(room)?{room,have:q.get('have')||''}:{})};
    }
    if(action==='people'){
      const name=typeof d.name==='string'?d.name.trim().replace(/^@/,''):'';
      if(name&&!nameOK(name))fail(400,'Enter a Roblox username.');
      return response(200,await call('nova_people',{p_actor:id,p_name:name||null}));
    }
    // The public server you're in, for the Join button. Nothing takes it away.
    if(action==='playing'){
      if(d.place===undefined&&d.server===undefined)return response(200,await call('nova_playing',{p_actor:id,p_place:null,p_server:null,p_game:null}));
      if(!idOK(d.place)||!uuidOK(d.server))fail(400,'Invalid server.');
      let game='Roblox game';try{game=cleanText(d.game,80);}catch{}
      return response(200,await call('nova_playing',{p_actor:id,p_place:d.place,p_server:d.server,p_game:game}));
    }
    if(['friend/request','friend/respond','friend/remove','block','unblock','report','invite/request','call/signal'].includes(action)&&!idOK(d.id))fail(400,'Invalid account.');
    if(action==='invite/respond'&&!uuidOK(d.id))fail(400,'Invalid identifier.');
    if(['messages','message','room/respond','room/leave','call/join'].includes(action)&&!uuidOK(d.room))fail(400,'Invalid room.');
    if(action==='message'){
      await rate('messages:'+id,20);if(d.room===globalRoom)await rate('global:'+id,10);d.text=cleanText(d.text||'Game invite');
      if(d.invite){d.invite=validInvite(d.invite);if(!d.invite)fail(400,'Use a valid Roblox game or server link.');}
    }
    if(action==='room/create'){
      if(!Array.isArray(d.ids)||d.ids.length>9||!d.ids.every(idOK)||new Set(d.ids).size!==d.ids.length)fail(400,'Choose valid people.');
      await rate('rooms:'+id,30,600);
      if(d.kind==='group')d.name=cleanText(d.name||'Nova group',40);
    }
    if(action==='invite/request'){
      await rate('invites:'+id,10);d.link=validInvite(d.link);if(!d.link)fail(400,'Use a valid Roblox game or server link.');
    }
    if(action==='friend/request')await rate('requests:'+id,20);
    if(action==='report'){await rate('reports:'+id,10);d.reason=String(d.reason||'').trim().slice(0,500);if(!d.reason)fail(400,'Add a reason.');}
    if(action==='call/join'){if(!voiceReady)fail(403,'Calls are not set up on this server yet.');await rate('calls:'+id,20);}
    if(action==='call/signal'&&(!['offer','answer'].includes(d.signal?.type)||typeof d.signal?.data!=='string'||d.signal.data.length>30000))fail(400,'Invalid signal.');
    const result=await rpc(action,id,d);
    if(action==='sync'||action==='home')result.voiceAvailable=voiceReady;
    if(action==='call/join')result.ice=await relay(env,id);
    return response(200,result);
  }catch(e){
    if(e instanceof Problem)return response(e.status,{error:e.message});
    return response(503,{error:'Service unavailable. Try again later.'});
  }
}
