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
async function findRoblox(text,fetcher){
  const ask=async(url,init)=>{
    const r=await fetcher(url,{...init,redirect:'error',signal:AbortSignal.timeout(12000)});
    if(r.status===400||r.status===404)return null;
    if(!r.ok)fail(503,'Roblox lookup is unavailable. Try again later.');
    return r.json();
  };
  let p=idOK(text)?await ask('https://users.roblox.com/v1/users/'+text):null;
  if(!p||p.isBanned)p=nameOK(text)?(await ask('https://users.roblox.com/v1/usernames/users',{method:'POST',headers:{'Content-Type':'application/json'},
    body:JSON.stringify({usernames:[text],excludeBannedUsers:true})}))?.data?.[0]:null;
  if(!p||!idOK(String(p.id))||!nameOK(p.name))fail(404,'No Roblox account has that username or ID.');
  return {roblox:String(p.id),username:p.name,display:String(p.displayName||p.name).slice(0,50)};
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
    if(action==='auth/join'){
      const name=typeof d.name==='string'?d.name.trim().replace(/^@/,''):'';
      if(!nameOK(name)&&!idOK(name))fail(400,'Enter your Roblox username or ID.');
      await rate('join:'+ip,20,600);
      const session=token();
      await call('nova_signin',{p_data:{...await findRoblox(name,fetcher),id:newID(),tokenHash:await hash(session)}});
      return response(200,{token:session});
    }
    // Not Authorization: Supabase's gateway treats that header as a JWT.
    const session=req.headers.get('x-nova-session');
    if(!tokenOK(session))fail(401,'Sign in to Nova Social.');
    const tokenHash=await hash(session), {id}=await rpc('auth',tokenHash);
    await rate('user:'+id,180);
    const voiceReady=!!(env.TURN_URLS&&env.TURN_SHARED_SECRET);
    if(action==='ice'){
      const me=await rpc('me',id);
      if(!me.voice||!voiceReady)fail(403,'Voice relay is unavailable.');
      const username=(Math.floor(Date.now()/1000)+600)+':'+id;
      const key=await crypto.subtle.importKey('raw',new TextEncoder().encode(env.TURN_SHARED_SECRET),{name:'HMAC',hash:'SHA-1'},false,['sign']);
      const sig=await crypto.subtle.sign('HMAC',key,new TextEncoder().encode(username));
      const urls=env.TURN_URLS.split(',').map(x=>x.trim()).filter(x=>/^turns?:[^\s]+$/.test(x));
      if(!urls.length)fail(503,'Voice relay is not configured.');
      return response(200,{urls,username,credential:btoa(String.fromCharCode(...new Uint8Array(sig)))});
    }
    const allowed=['me','home','sync','logout','people','friend/request','friend/respond','friend/remove','block','unblock','report',
      'invite/request','invite/respond','room/create','room/respond','messages','message','call/start','call/respond','call/signal','call/end'];
    if(!allowed.includes(action))fail(404,'Not found.');
    if(action==='logout')d={tokenHash};
    if(action==='sync')d={since:Math.max(0,Math.min(Number.MAX_SAFE_INTEGER,Math.floor(Number(url.searchParams.get('since'))||0)))};
    if(action==='people'){
      const name=typeof d.name==='string'?d.name.trim().replace(/^@/,''):'';
      if(name&&!nameOK(name))fail(400,'Enter a Roblox username.');
      return response(200,await call('nova_people',{p_actor:id,p_name:name||null}));
    }
    if(['friend/request','friend/respond','friend/remove','block','unblock','report','invite/request','call/start'].includes(action)&&!idOK(d.id))fail(400,'Invalid account.');
    if(['invite/respond','call/respond','call/signal','call/end'].includes(action)&&!uuidOK(d.id))fail(400,'Invalid identifier.');
    if(['messages','message','room/respond'].includes(action)&&!uuidOK(d.room))fail(400,'Invalid room.');
    if(action==='message'){
      await rate('messages:'+id,20);d.text=cleanText(d.text||'Game invite');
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
    if(action==='call/start'&&!voiceReady)fail(403,'Voice relay is unavailable.');
    if(action==='call/signal'&&(!['offer','answer','candidate'].includes(d.signal?.type)||typeof d.signal?.data!=='string'||d.signal.data.length>30000))fail(400,'Invalid signal.');
    const result=await rpc(action,id,d);
    if(action==='sync'||action==='home')result.voiceAvailable=voiceReady;
    return response(200,result);
  }catch(e){
    if(e instanceof Problem)return response(e.status,{error:e.message});
    return response(503,{error:'Service unavailable. Try again later.'});
  }
}
