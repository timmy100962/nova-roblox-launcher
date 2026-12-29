import { DatabaseSync } from 'node:sqlite';
import { mkdirSync, chmodSync } from 'node:fs';
import path from 'node:path';
import os from 'node:os';
const dbPath=path.resolve(process.env.NOVA_DB || path.join(os.homedir(),'.nova-social','social.sqlite'));
mkdirSync(path.dirname(dbPath),{recursive:true,mode:0o700});
const db=new DatabaseSync(dbPath);
try { chmodSync(dbPath,0o600); } catch {}
db.exec('PRAGMA busy_timeout=5000; CREATE TABLE IF NOT EXISTS approved(id TEXT PRIMARY KEY,voice INTEGER NOT NULL DEFAULT 0); CREATE TABLE IF NOT EXISTS sessions(hash TEXT PRIMARY KEY,user TEXT NOT NULL,expires INTEGER NOT NULL);');
const [action,id,...args]=process.argv.slice(2);
if (['approve','remove'].includes(action) && /^[1-9][0-9]{0,19}$/.test(id||'')) {
  if (action==='approve') db.prepare('INSERT INTO approved(id,voice) VALUES(?,?) ON CONFLICT(id) DO UPDATE SET voice=excluded.voice').run(id,args.includes('--voice')?1:0);
  else {
    db.prepare('DELETE FROM approved WHERE id=?').run(id);
    db.prepare('DELETE FROM sessions WHERE user=?').run(id);
  }
  console.log(action==='approve'?'Account approved.':'Account access removed.');
} else if (action==='list') console.log(db.prepare('SELECT * FROM approved ORDER BY id').all());
else if (action==='reports') {
  try { console.log(db.prepare('SELECT * FROM reports ORDER BY created DESC LIMIT 100').all()); }
  catch { console.log('No reports yet.'); }
} else {
  console.log('Usage: node manage.mjs approve ROBLOX_USER_ID [--voice] | remove ID | list | reports');
  process.exitCode=1;
}
db.close();
