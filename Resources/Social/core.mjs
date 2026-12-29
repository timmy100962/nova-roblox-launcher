import http from 'node:http';
import { DatabaseSync } from 'node:sqlite';
import { randomBytes, randomInt, randomUUID, createHash, createHmac, timingSafeEqual } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import path from 'node:path';
import { isIP } from 'node:net';

const publicDir = fileURLToPath(new URL('./public/', import.meta.url));
const token = () => randomBytes(32).toString('base64url');
const hash = s => createHash('sha256').update(s).digest('hex');
const challenge = s => createHash('sha256').update(s).digest('base64url');
const equal = (a,b) => typeof a === 'string' && typeof b === 'string' && a.length === b.length &&
  Buffer.byteLength(a) === Buffer.byteLength(b) && timingSafeEqual(Buffer.from(a),Buffer.from(b));
const idOK = s => typeof s === 'string' && /^[1-9][0-9]{0,19}$/.test(s);
const uuidOK = s => typeof s === 'string' && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(s);
class Problem extends Error { constructor(code,message) { super(message); this.code=code; } }
const fail = (code,message) => { throw new Problem(code,message); };

export function validInvite(value) {
  if (typeof value !== 'string' || value.length > 500) return null;
  try {
    const u = new URL(value);
    if (u.protocol !== 'https:' || u.hostname !== 'www.roblox.com' || u.port || u.username || u.password) return null;
    const match = u.pathname.match(/^\/games\/([1-9][0-9]{0,19})(?:\/[^/]*)?\/?$/);
    if (match) {
      const instance = u.searchParams.get('gameInstanceId');
      const privateCode = u.searchParams.get('privateServerLinkCode');
      if (instance && !uuidOK(instance)) return null;
      if (privateCode && !/^[A-Za-z0-9_-]{1,100}$/.test(privateCode)) return null;
      const clean = new URL('https://www.roblox.com/games/' + match[1]);
      if (instance) clean.searchParams.set('gameInstanceId',instance);
      if (privateCode) clean.searchParams.set('privateServerLinkCode',privateCode);
      return clean.href;
    }
    if (u.pathname === '/games/start' || u.pathname === '/share') {
      const place = u.searchParams.get('placeId'), instance = u.searchParams.get('gameInstanceId');
      if (u.pathname === '/games/start' && idOK(place) && (!instance || uuidOK(instance))) {
        const clean = new URL('https://www.roblox.com/games/start');
        clean.searchParams.set('placeId',place);
        if (instance) clean.searchParams.set('gameInstanceId',instance);
        return clean.href;
      }
      const code = u.searchParams.get('code');
      if (u.pathname === '/share' && u.searchParams.get('type') === 'Server' && /^[A-Za-z0-9_-]{1,100}$/.test(code || ''))
        return 'https://www.roblox.com/share?code=' + encodeURIComponent(code) + '&type=Server';
    }
  } catch {}
  return null;
}

// Mild profanity is permitted. Apply this same check on the server to every message and group name.
// This is a basic filter. Public operation also needs human moderation and age-appropriate safeguards.
export function cleanText(value, max=500) {
  if (typeof value !== 'string') fail(400,'Enter text.');
  const text = value.normalize('NFKC').replace(/[\u0000-\u0008\u000b-\u001f\u007f-\u009f\u200b-\u200f\u202a-\u202e\u2060-\u206f\ufeff]/g,'').trim();
  if (!text || [...text].length > max) fail(400,'Text must be between 1 and ' + max + ' characters.');
  const folded = text.toLowerCase().replace(/[013457@$]/g, c => ({'0':'o','1':'i','3':'e','4':'a','5':'s','7':'t','@':'a','$':'s'}[c]));
  if (/\b(?:https?:|www\.|discord\.gg|t\.me\/)|[\w.+-]+@[\w.-]+\.[a-z]{2,}|\b(?:\d[\s().+-]*){9,}\b/i.test(text) ||
      /\b(?:kill yourself|kys|rape|sexual assault|nudes?|send pics|child porn|doxx?|home address|phone number|racial slur)\b/i.test(folded) ||
      /\b(?:fuck|screw)\s+(?:you|yourself)\b/i.test(folded))
    fail(400,'Please remove harmful language, contact details or links.');
  return text;
}

async function robloxExchange(config, code, verifier) {
  const form = new URLSearchParams({client_id:config.clientID,client_secret:config.clientSecret,
    grant_type:'authorization_code',code,code_verifier:verifier,redirect_uri:config.base + '/oauth/callback'});
  const t = await fetch('https://apis.roblox.com/oauth/v1/token',{method:'POST',body:form,redirect:'error',signal:AbortSignal.timeout(15000)});
  if (!t.ok) throw new Error('OAuth exchange failed');
  const data = await t.json();
  if (typeof data.access_token !== 'string') throw new Error('No access token');
  const r = await fetch('https://apis.roblox.com/oauth/v1/userinfo',{
    headers:{Authorization:'Bearer ' + data.access_token},redirect:'error',signal:AbortSignal.timeout(15000)});
  if (!r.ok) throw new Error('User info failed');
  return await r.json(); // Roblox tokens are discarded after verifying the identity.
}

export function createService(config, exchange=robloxExchange) {
  const db = new DatabaseSync(config.dbPath || ':memory:');
  db.exec(`PRAGMA journal_mode=WAL; PRAGMA foreign_keys=ON;
    CREATE TABLE IF NOT EXISTS approved(id TEXT PRIMARY KEY, voice INTEGER NOT NULL DEFAULT 0);
    CREATE TABLE IF NOT EXISTS users(id TEXT PRIMARY KEY, username TEXT NOT NULL, display TEXT NOT NULL, picture TEXT);
    CREATE TABLE IF NOT EXISTS sessions(hash TEXT PRIMARY KEY, user TEXT NOT NULL, expires INTEGER NOT NULL);
    CREATE TABLE IF NOT EXISTS relations(a TEXT NOT NULL,b TEXT NOT NULL,status TEXT NOT NULL,PRIMARY KEY(a,b));
    CREATE TABLE IF NOT EXISTS blocks(a TEXT NOT NULL,b TEXT NOT NULL,PRIMARY KEY(a,b));
    CREATE TABLE IF NOT EXISTS rooms(id TEXT PRIMARY KEY, kind TEXT NOT NULL, name TEXT NOT NULL, owner TEXT NOT NULL);
    CREATE TABLE IF NOT EXISTS members(room TEXT NOT NULL,user TEXT NOT NULL,status TEXT NOT NULL,PRIMARY KEY(room,user));
    CREATE TABLE IF NOT EXISTS messages(id TEXT PRIMARY KEY,room TEXT NOT NULL,sender TEXT NOT NULL,body TEXT NOT NULL,invite TEXT,created INTEGER NOT NULL);
    CREATE TABLE IF NOT EXISTS reports(id TEXT PRIMARY KEY,reporter TEXT NOT NULL,target TEXT NOT NULL,reason TEXT NOT NULL,created INTEGER NOT NULL);
    CREATE TABLE IF NOT EXISTS game_invites(id TEXT PRIMARY KEY,sender TEXT NOT NULL,receiver TEXT NOT NULL,link TEXT NOT NULL,created INTEGER NOT NULL);
  `);
  const get = (q,...p) => db.prepare(q).get(...p);
  const all = (q,...p) => db.prepare(q).all(...p);
  const run = (q,...p) => db.prepare(q).run(...p);
  const flows = new Map(), calls = new Map(), events = new Map(), rates = new Map();
  let seq=0;
  function event(user, data) {
    const list = events.get(user) || [];
    list.push({seq:++seq, ...data, at:Date.now()});
    events.set(user,list.slice(-200));
  }
  function blocked(a,b) { return !!get('SELECT 1 FROM blocks WHERE (a=? AND b=?) OR (a=? AND b=?)',a,b,b,a); }
  function friends(a,b) {
    return !blocked(a,b) && !!get("SELECT 1 FROM relations WHERE ((a=? AND b=?) OR (a=? AND b=?)) AND status='accepted'",a,b,b,a);
  }
  function user(id) {
    return get('SELECT u.*, a.voice FROM users u JOIN approved a ON a.id=u.id WHERE u.id=?',id);
  }
  function roomAccess(room,id) {
    return !!get("SELECT 1 FROM members WHERE room=? AND user=? AND status='joined'",room,id);
  }
  function roomUsers(room) {
    return all("SELECT user FROM members WHERE room=? AND status='joined'",room).map(r=>r.user);
  }
  function allowedRoom(room,id) {
    if (!roomAccess(room,id)) fail(403,'Room access denied.');
    const members=roomUsers(room);
    if (members.some(x=>x!==id && blocked(id,x))) fail(403,'This room contains a blocked account.');
    return members;
  }
  function auth(req) {
    const h=req.headers.authorization || '';
    const m=h.match(/^Bearer ([A-Za-z0-9_-]{43})$/);
    if (!m) fail(401,'Sign in to Nova Social.');
    const session=get('SELECT user FROM sessions WHERE hash=? AND expires>?',hash(m[1]),Date.now());
    const u=session && user(session.user);
    if (!u) fail(401,'Your session expired or access was removed.');
    return u;
  }
  function cleanup() {
    const now=Date.now();
    run('DELETE FROM game_invites WHERE created<?',now-86400000);
    run('DELETE FROM sessions WHERE expires<?',now);
    for (const [k,v] of flows) if (v.expires<now) flows.delete(k);
    for (const [k,c] of calls) {
      const expired = now-c.created > (c.status==='ringing'?60000:7200000) ||
        (c.status==='active' && (now-c.seenA>45000 || now-c.seenB>45000));
      if (expired) { event(c.a,{type:'call-end',id:k}); event(c.b,{type:'call-end',id:k}); calls.delete(k); }
    }
    for (const [k,list] of events) {
      const kept=list.filter(e=>now-e.at<120000);
      if (kept.length) events.set(k,kept); else events.delete(k);
    }
    for (const [k,v] of rates) if (now-v.start>60000) rates.delete(k);
  }
  function limit(key, max) {
    const now=Date.now(), r=rates.get(key);
    if (!r || now-r.start>60000) rates.set(key,{start:now,n:1});
    else if (++r.n>max) fail(429,'Please wait before trying again.');
  }
  function voiceReady() { return !!(config.turnURLs?.length && config.turnSecret); }
  function safeProfile(raw) {
    if (!idOK(raw.sub) || typeof raw.preferred_username!=='string' || !/^[A-Za-z0-9_]{1,32}$/.test(raw.preferred_username))
      fail(400,'Roblox did not provide a valid profile.');
    let picture=null;
    try {
      const u=new URL(raw.picture);
      if (u.protocol==='https:' && u.hostname==='tr.rbxcdn.com' && !u.port && !u.username && !u.password) picture=u.href;
    } catch {}
    const display=String(raw.name || raw.preferred_username).replace(/[\u0000-\u001f]/g,'').slice(0,50);
    return {id:raw.sub,username:raw.preferred_username,display,picture};
  }
  function send(res,status,body) {
    res.writeHead(status,{'Content-Type':'application/json; charset=utf-8','Cache-Control':'no-store'});
    res.end(JSON.stringify(body));
  }
  function page(res,status,text) {
    res.writeHead(status,{'Content-Type':'text/html; charset=utf-8','Cache-Control':'no-store'});
    res.end('<!doctype html><meta charset="utf-8"><title>Nova Social</title><main>' + text + '</main>');
  }
  async function body(req) {
    if (!(req.headers['content-type'] || '').startsWith('application/json')) fail(415,'JSON required.');
    let size=0, chunks=[];
    for await (const chunk of req) {
      size+=chunk.length; if (size>40000) fail(413,'Request too large.'); chunks.push(chunk);
    }
    try { const v=JSON.parse(Buffer.concat(chunks).toString()); if (!v || Array.isArray(v) || typeof v!=='object') throw 0; return v; }
    catch { fail(400,'Invalid JSON.'); }
  }
  function findCall(id,uid) {
    const c=calls.get(id);
    if (!c || (c.a!==uid && c.b!==uid)) fail(404,'Call not found.');
    return c;
  }
  function publicUser(u) { return {id:u.id,username:u.username,display:u.display,picture:u.picture,voice:!!u.voice}; }
  function sync(uid,after) {
    const friendRows=all("SELECT CASE WHEN a=? THEN b ELSE a END AS id FROM relations WHERE (a=? OR b=?) AND status='accepted'",uid,uid,uid);
    const friendList=friendRows.map(r=>user(r.id)).filter(u=>u && !blocked(uid,u.id)).map(publicUser);
    const requests=all("SELECT a FROM relations WHERE b=? AND status='pending'",uid).map(r=>user(r.a)).filter(u=>u && !blocked(uid,u.id)).map(publicUser);
    const rooms=all('SELECT r.*,m.status FROM rooms r JOIN members m ON m.room=r.id WHERE m.user=?',uid)
      .filter(r=>!roomUsers(r.id).some(x=>x!==uid && blocked(uid,x)))
      .map(r=>({...r,people:all("SELECT u.id,u.username,u.display FROM users u JOIN members m ON m.user=u.id WHERE m.room=? AND m.status='joined'",r.id)}));
    const activeCalls=[];
    for (const c of calls.values()) if (c.a===uid || c.b===uid) {
      if (c.a===uid) c.seenA=Date.now(); else c.seenB=Date.now();
      activeCalls.push({id:c.id,peer:c.a===uid?c.b:c.a,initiator:c.a===uid,status:c.status});
    }
    const invites=all('SELECT i.id,i.sender,u.username,u.display,u.picture FROM game_invites i JOIN users u ON u.id=i.sender WHERE i.receiver=?',uid)
      .filter(i=>!blocked(uid,i.sender));
    const blocks=all('SELECT b.b AS id,u.username,u.display,u.picture FROM blocks b JOIN users u ON u.id=b.b WHERE b.a=?',uid);
    return {friends:friendList,requests,rooms,invites,blocks,calls:activeCalls,voiceAvailable:voiceReady(),
      events:(events.get(uid)||[]).filter(e=>e.seq>after),cursor:seq};
  }
  const server=http.createServer(async(req,res)=>{
    res.setHeader('X-Content-Type-Options','nosniff');
    res.setHeader('Referrer-Policy','no-referrer');
    res.setHeader('X-Frame-Options','DENY');
    res.setHeader('Permissions-Policy','camera=(), microphone=(self), geolocation=()');
    res.setHeader('Content-Security-Policy',"default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' https://tr.rbxcdn.com; media-src 'self' blob:; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'self'");
    try {
      cleanup();
      const url=new URL(req.url,config.base);
      const route=url.pathname;
      const socketIP=req.socket.remoteAddress || 'local';
      const forwarded=String(req.headers['x-forwarded-for']||'').split(',').at(-1).trim();
      const clientIP=config.trustLoopbackProxy && ['127.0.0.1','::1','::ffff:127.0.0.1'].includes(socketIP) && isIP(forwarded) ? forwarded : socketIP;
      limit('ip:'+clientIP,2400);
      if (req.method==='POST' && req.headers.origin!==new URL(config.base).origin)
        fail(403,'Invalid request origin.');
      if (req.method==='GET' && ['/', '/app.js','/style.css'].includes(route)) {
        const file=route==='/'?'index.html':route.slice(1);
        const type=file.endsWith('.js')?'text/javascript':file.endsWith('.css')?'text/css':'text/html';
        res.writeHead(200,{'Content-Type':type+'; charset=utf-8','Cache-Control':'no-store'});
        return res.end(readFileSync(path.join(publicDir,file)));
      }
      if (req.method==='GET' && route==='/auth/start') {
        const f=flows.get(url.searchParams.get('state'));
        if (!f || f.started) return page(res,400,'This sign-in link expired. Return to Nova and try again.');
        f.started=true;
        const dest=new URL('https://apis.roblox.com/oauth/v1/authorize');
        dest.search=new URLSearchParams({client_id:config.clientID,redirect_uri:config.base+'/oauth/callback',
          scope:'openid profile',response_type:'code',state:f.state,code_challenge:challenge(f.verifier),code_challenge_method:'S256'});
        res.writeHead(302,{Location:dest.href,'Cache-Control':'no-store'}); return res.end();
      }
      if (req.method==='GET' && route==='/oauth/callback') {
        const state=url.searchParams.get('state'), f=flows.get(state), code=url.searchParams.get('code');
        if (!f || !f.started || !code || f.used) return page(res,400,'Sign-in expired or was cancelled. Return to Nova.');
        f.used=true;
        try {
          const p=safeProfile(await exchange(config,code,f.verifier));
          if (!get('SELECT 1 FROM approved WHERE id=?',p.id)) { f.error='This Roblox account is not approved for this private Nova service.'; return page(res,403,f.error); }
          run('INSERT INTO users(id,username,display,picture) VALUES(?,?,?,?) ON CONFLICT(id) DO UPDATE SET username=excluded.username,display=excluded.display,picture=excluded.picture',p.id,p.username,p.display,p.picture);
          f.user=p.id; f.confirm=String(randomInt(100000,1000000));
          return page(res,200,'<h2>Return to Nova</h2><p>Enter this confirmation code in Nova</p><h1>'+f.confirm+'</h1>');
        } catch { f.error='Roblox sign-in failed. Try again.'; return page(res,400,f.error); }
      }
      if (req.method!=='POST' && req.method!=='GET') fail(405,'Method not allowed.');
      if (route==='/api/status' && req.method==='GET') return send(res,200,{configured:!!(config.clientID && config.clientSecret),voiceAvailable:voiceReady()});
      if (route==='/api/auth/begin' && req.method==='POST') {
        if (!config.clientID || !config.clientSecret) fail(503,'The service operator must configure Roblox OAuth first.');
        limit('auth:'+clientIP,20);
        const state=token(), secret=token();
        flows.set(state,{state,secretHash:hash(secret),verifier:token(),expires:Date.now()+600000});
        return send(res,200,{state,secret,url:config.base+'/auth/start?state='+state});
      }
      if (route==='/api/auth/finish' && req.method==='POST') {
        const b=await body(req), f=flows.get(b.state);
        limit('confirm:'+String(b.state).slice(0,48),8);
        if (!f || !equal(hash(String(b.secret||'')),f.secretHash)) fail(400,'Sign-in expired.');
        if (f.error) { flows.delete(b.state); fail(403,f.error); }
        if (!f.user || !equal(String(b.code||''),f.confirm)) fail(400,'Enter the confirmation code shown in your browser.');
        if (!get('SELECT 1 FROM approved WHERE id=?',f.user)) fail(403,'Access removed.');
        const session=token();
        run('INSERT INTO sessions(hash,user,expires) VALUES(?,?,?)',hash(session),f.user,Date.now()+7*86400000);
        flows.delete(b.state); return send(res,200,{token:session});
      }
      const u=auth(req), uid=u.id;
      limit('user:'+uid,180);
      if (route==='/api/me' && req.method==='GET') return send(res,200,publicUser(u));
      if (route==='/api/home' && req.method==='GET') return send(res,200,{me:publicUser(u),...sync(uid,seq)});
      if (route==='/api/sync' && req.method==='GET') return send(res,200,sync(uid,Math.max(0,Number(url.searchParams.get('since'))||0)));
      if (req.method!=='POST') fail(404,'Not found.');
      const b=await body(req);
      if (route==='/api/logout') { run('DELETE FROM sessions WHERE hash=?',hash(req.headers.authorization.slice(7))); return send(res,200,{ok:true}); }
      if (route==='/api/profile') {
        const name=String(b.username||'').trim();
        if (!/^[A-Za-z0-9_]{1,32}$/.test(name)) fail(400,'Enter an exact Roblox username.');
        const p=get('SELECT u.*,a.voice FROM users u JOIN approved a ON a.id=u.id WHERE lower(u.username)=lower(?)',name);
        if (!p || p.id===uid || blocked(uid,p.id)) fail(404,'Account not found.');
        return send(res,200,publicUser(p));
      }
      if (route==='/api/friend/request') {
        const target=String(b.id||'');
        if (!idOK(target) || target===uid || !user(target) || blocked(uid,target)) fail(404,'Account unavailable.');
        if (get('SELECT 1 FROM relations WHERE (a=? AND b=?) OR (a=? AND b=?)',uid,target,target,uid)) fail(409,'A friendship or request already exists.');
        limit('requests:'+uid,20);
        run("INSERT INTO relations(a,b,status) VALUES(?,?,'pending')",uid,target);
        return send(res,200,{ok:true});
      }
      if (route==='/api/friend/respond') {
        const target=String(b.id||'');
        if (!idOK(target)) fail(400,'Invalid account.');
        if (b.accept===true && !blocked(uid,target))
          run("UPDATE relations SET status='accepted' WHERE a=? AND b=? AND status='pending'",target,uid);
        else run("DELETE FROM relations WHERE a=? AND b=? AND status='pending'",target,uid);
        return send(res,200,{ok:true});
      }
      if (route==='/api/friend/remove') {
        const target=String(b.id||'');
        if (!idOK(target)) fail(400,'Invalid account.');
        run('DELETE FROM relations WHERE (a=? AND b=?) OR (a=? AND b=?)',uid,target,target,uid);
        const dms=all("SELECT r.id FROM rooms r JOIN members a ON a.room=r.id JOIN members b ON b.room=r.id WHERE r.kind='dm' AND a.user=? AND b.user=?",uid,target);
        for (const dm of dms) run('DELETE FROM members WHERE room=? AND user IN (?,?)',dm.id,uid,target);
        for (const [id,c] of calls) if ((c.a===uid && c.b===target)||(c.b===uid && c.a===target)) {
          event(c.a,{type:'call-end',id}); event(c.b,{type:'call-end',id}); calls.delete(id);
        }
        return send(res,200,{ok:true});
      }
      if (route==='/api/unblock') {
        const target=String(b.id||'');
        if (!idOK(target)) fail(400,'Invalid account.');
        run('DELETE FROM blocks WHERE a=? AND b=?',uid,target);
        return send(res,200,{ok:true});
      }
      if (route==='/api/invite/request') {
        const target=String(b.id||''), link=validInvite(b.link);
        if (!idOK(target) || target===uid || !user(target) || blocked(uid,target)) fail(404,'Account unavailable.');
        if (!link) fail(400,'Use a valid Roblox game or server link.');
        limit('invites:'+uid,10);
        if (get('SELECT 1 FROM game_invites WHERE sender=? AND receiver=? AND created>?',uid,target,Date.now()-3600000))
          fail(429,'An invite was already sent to this account recently.');
        run('INSERT INTO game_invites VALUES(?,?,?,?,?)',randomUUID(),uid,target,link,Date.now());
        return send(res,200,{ok:true});
      }
      if (route==='/api/invite/respond') {
        if (!uuidOK(b.id)) fail(400,'Invalid invite.');
        const invite=get('SELECT * FROM game_invites WHERE id=? AND receiver=?',b.id,uid);
        if (!invite || blocked(uid,invite.sender)) fail(404,'Invite unavailable.');
        run('DELETE FROM game_invites WHERE id=?',b.id);
        return send(res,200,{link:b.accept===true?invite.link:null});
      }
      if (route==='/api/block') {
        const target=String(b.id||'');
        if (!idOK(target) || target===uid || !user(target)) fail(400,'Invalid account.');
        run('INSERT OR IGNORE INTO blocks(a,b) VALUES(?,?)',uid,target);
        run('DELETE FROM relations WHERE (a=? AND b=?) OR (a=? AND b=?)',uid,target,target,uid);
        for (const [id,c] of calls) if ((c.a===uid && c.b===target)||(c.b===uid && c.a===target)) {
          event(c.a,{type:'call-end',id}); event(c.b,{type:'call-end',id}); calls.delete(id);
        }
        return send(res,200,{ok:true});
      }
      if (route==='/api/report') {
        const target=String(b.id||'');
        if (!idOK(target) || target===uid || !user(target)) fail(400,'Invalid account.');
        limit('reports:'+uid,10);
        const reason=String(b.reason||'').trim().slice(0,500);
        if (!reason) fail(400,'Add a reason.');
        run('INSERT INTO reports VALUES(?,?,?,?,?)',randomUUID(),uid,target,reason,Date.now());
        return send(res,200,{ok:true});
      }
      if (route==='/api/room/create') {
        const targets=Array.isArray(b.ids)?[...new Set(b.ids.map(String))]:[];
        if (!targets.length || targets.length>9 || targets.some(t=>!idOK(t)||!friends(uid,t))) fail(403,'Choose accepted friends.');
        const kind=b.kind==='group'?'group':'dm';
        if (kind==='dm' && targets.length!==1) fail(400,'Choose one friend.');
        if (kind==='dm') {
          const existing=get("SELECT r.id FROM rooms r JOIN members a ON a.room=r.id JOIN members b ON b.room=r.id WHERE r.kind='dm' AND a.user=? AND b.user=?",uid,targets[0]);
          if (existing) return send(res,200,{id:existing.id});
        }
        const name=kind==='group'?cleanText(b.name || 'Nova group',40):'Direct message', id=randomUUID();
        run('INSERT INTO rooms VALUES(?,?,?,?)',id,kind,name,uid);
        run("INSERT INTO members VALUES(?,?,'joined')",id,uid);
        for (const t of targets) run('INSERT INTO members VALUES(?,?,?)',id,t,kind==='dm'?'joined':'pending');
        return send(res,200,{id});
      }
      if (route==='/api/room/respond') {
        if (!uuidOK(b.room)) fail(400,'Invalid room.');
        const pending=get("SELECT r.owner FROM rooms r JOIN members m ON m.room=r.id WHERE r.id=? AND m.user=? AND m.status='pending'",b.room,uid);
        if (!pending) fail(404,'Invitation not found.');
        if (b.accept===true && friends(uid,pending.owner) && !roomUsers(b.room).some(x=>blocked(uid,x)))
          run("UPDATE members SET status='joined' WHERE room=? AND user=?",b.room,uid);
        else run('DELETE FROM members WHERE room=? AND user=?',b.room,uid);
        return send(res,200,{ok:true});
      }
      if (route==='/api/messages') {
        if (!uuidOK(b.room)) fail(400,'Invalid room.');
        allowedRoom(b.room,uid);
        const rows=all('SELECT * FROM messages WHERE room=? ORDER BY created DESC LIMIT 80',b.room).reverse();
        return send(res,200,{messages:rows});
      }
      if (route==='/api/message') {
        if (!uuidOK(b.room)) fail(400,'Invalid room.');
        allowedRoom(b.room,uid); limit('messages:'+uid,20);
        const bodyText=cleanText(b.text || 'Game invite');
        const invite=b.invite ? validInvite(b.invite):null;
        if (b.invite && !invite) fail(400,'Use a valid Roblox game or server link.');
        const id=randomUUID();
        run('INSERT INTO messages VALUES(?,?,?,?,?,?)',id,b.room,uid,bodyText,invite,Date.now());
        return send(res,200,{id});
      }
      if (route==='/api/ice') {
        if (!u.voice || !voiceReady()) fail(403,'Voice relay is unavailable.');
        const username=String(Math.floor(Date.now()/1000)+600)+':'+uid;
        const credential=createHmac('sha1',config.turnSecret).update(username).digest('base64');
        return send(res,200,{urls:config.turnURLs,username,credential});
      }
      if (route==='/api/call/start') {
        const target=String(b.id||''), peer=user(target);
        if (!u.voice || !peer?.voice || !voiceReady() || !friends(uid,target)) fail(403,'Voice is available only to approved, accepted friends.');
        if ([...calls.values()].some(c=>[c.a,c.b].some(x=>x===uid||x===target))) fail(409,'Someone is already in a call.');
        const id=randomUUID(), now=Date.now();
        calls.set(id,{a:uid,b:target,status:'ringing',created:now,seenA:now,seenB:now});
        return send(res,200,{id});
      }
      if (route==='/api/call/respond') {
        const c=findCall(b.id,uid);
        if (c.b!==uid || c.status!=='ringing') fail(403,'Call cannot be answered.');
        if (b.accept===true && friends(c.a,c.b)) { c.status='active'; c.seenA=c.seenB=Date.now(); }
        else { calls.delete(b.id); event(c.a,{type:'call-end',id:b.id}); }
        return send(res,200,{ok:true});
      }
      if (route==='/api/call/signal') {
        const c=findCall(b.id,uid);
        if (c.status!=='active' || !friends(c.a,c.b)) fail(403,'Call is not active.');
        const d=b.signal;
        if (!d || !['offer','answer','candidate'].includes(d.type) || typeof d.data!=='string' || d.data.length>30000) fail(400,'Invalid signal.');
        event(uid===c.a?c.b:c.a,{type:'signal',id:b.id,signal:{type:d.type,data:d.data}});
        return send(res,200,{ok:true});
      }
      if (route==='/api/call/end') {
        const c=findCall(b.id,uid); calls.delete(b.id);
        event(uid===c.a?c.b:c.a,{type:'call-end',id:b.id}); return send(res,200,{ok:true});
      }
      fail(404,'Not found.');
    } catch (e) {
      if (!res.headersSent) send(res,e instanceof Problem?e.code:500,{error:e instanceof Problem?e.message:'Service error.'});
      else res.end();
    }
  });
  server.on('close',()=>db.close());
  return {server,db};
}
