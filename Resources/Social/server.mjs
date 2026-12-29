import { createService } from './core.mjs';
import { mkdirSync, chmodSync } from 'node:fs';
import path from 'node:path';
import os from 'node:os';

const base = (process.env.NOVA_PUBLIC_URL || 'http://localhost:8787').replace(/\/+$/,'');
const u = new URL(base);
if (u.origin !== base || u.username || u.password ||
    !(u.protocol === 'https:' || (u.protocol === 'http:' && ['localhost','127.0.0.1','[::1]'].includes(u.hostname))))
  throw new Error('NOVA_PUBLIC_URL must be an HTTPS origin or a local HTTP origin.');
const dbPath = path.resolve(process.env.NOVA_DB || path.join(os.homedir(),'.nova-social','social.sqlite'));
mkdirSync(path.dirname(dbPath),{recursive:true,mode:0o700});
const config={base,dbPath,clientID:process.env.ROBLOX_CLIENT_ID || '',clientSecret:process.env.ROBLOX_CLIENT_SECRET || '',
  turnURLs:(process.env.TURN_URLS || '').split(',').map(s=>s.trim()).filter(s=>/^turns?:[A-Za-z0-9.:\[\]-]+(?:\?transport=(?:tcp|udp))?$/.test(s)),
  turnSecret:process.env.TURN_SHARED_SECRET || '',trustLoopbackProxy:process.env.TRUST_LOOPBACK_PROXY==='1'};
const {server}=createService(config);
try { chmodSync(dbPath,0o600); } catch {}
const port=Number(process.env.PORT || u.port || (u.protocol==='https:'?443:80));
server.listen(port,process.env.HOST || (u.hostname==='localhost'?'localhost':'127.0.0.1'),()=>{
  console.log('Nova Social listening on port '+port+'. Public origin: '+base);
  if (!config.clientID || !config.clientSecret) console.log('Roblox OAuth is not configured.');
});
for (const sig of ['SIGTERM','SIGINT']) process.on(sig,()=>server.close(()=>process.exit(0)));
