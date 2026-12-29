// Runs the real migration and Edge Function against an in-process Postgres, with Roblox and Supabase's HTTP layer faked.
import { readFileSync, readdirSync } from 'node:fs';
import { createRequire } from 'node:module';
import { pathToFileURL } from 'node:url';
import path from 'node:path';
import { createHash } from 'node:crypto';
import { handle } from '../Resources/Social/Supabase/supabase/functions/nova-social/handler.js';

const migrations=new URL('../Resources/Social/Supabase/supabase/migrations/',import.meta.url);
export const secret='sb_secret_test';
export const s256=s=>createHash('sha256').update(s).digest('base64url');
export async function loadPGlite(){
  try{return await import('@electric-sql/pglite');}catch{}
  if(!process.env.NOVA_PGLITE)return null;
  return import(pathToFileURL(createRequire(path.join(process.env.NOVA_PGLITE,'x.js')).resolve('@electric-sql/pglite')));
}
export async function createFake({PGlite},roblox){
  const db=new PGlite();
  // Supabase grants every new public function to these roles, so the migration has to take that back.
  await db.exec(`create role anon; create role authenticated; create role service_role;
    alter default privileges in schema public grant execute on functions to anon,authenticated,service_role;`);
  for(const f of readdirSync(migrations).sort())await db.exec(readFileSync(new URL(f,migrations),'utf8'));
  const env={SUPABASE_URL:'https://project.test',SUPABASE_SECRET_KEYS:JSON.stringify({default:secret})};
  const json=(status,data)=>new Response(JSON.stringify(data),{status});
  // Stands in for Roblox's sign-in: codes work once, and only with the verifier and app they were made for.
  const codes=new Map(), oauth={down:false,grant(user,challenge){const code='code-'+codes.size;codes.set(code,{user,challenge});return code;}};
  async function fetcher(url,init){
    if(url==='https://apis.roblox.com/oauth/v1/token'){
      if(oauth.down)return json(502,{});
      const f=init.body,c=codes.get(f.get('code'));codes.set(f.get('code'),null);
      if(!c||c.challenge!==s256(f.get('code_verifier'))||f.get('grant_type')!=='authorization_code'||
        f.get('client_id')!==env.ROBLOX_CLIENT_ID||f.get('client_secret')!==env.ROBLOX_CLIENT_SECRET)return json(400,{error:'invalid_grant'});
      return json(200,{access_token:'access-'+c.user});
    }
    if(url==='https://apis.roblox.com/oauth/v1/userinfo'){
      const p=roblox[init.headers.Authorization.replace('Bearer access-','')];
      return json(200,{sub:String(p.id),preferred_username:p.name,name:p.displayName});
    }
    const body=JSON.parse(init.body);
    if(url==='https://users.roblox.com/v1/usernames/users'){
      const p=roblox[body.usernames[0].toLowerCase()];
      return json(200,{data:p?[p]:[]});
    }
    const signin=url===env.SUPABASE_URL+'/rest/v1/rpc/nova_signin';
    if(!signin&&url!==env.SUPABASE_URL+'/rest/v1/rpc/nova_social')throw Error('Unexpected request '+url);
    if(init.headers.apikey!==secret||init.headers.Authorization)return json(401,{message:'Invalid JWT'});
    try{
      return json(200,await db.transaction(async tx=>{
        await tx.exec('set local role service_role');
        if(signin)return (await tx.query('select public.nova_signin($1::jsonb) as v',[JSON.stringify(body.p_data)])).rows[0].v;
        return (await tx.query('select public.nova_social($1,$2,$3::jsonb) as v',[body.p_action,body.p_actor,JSON.stringify(body.p_data)])).rows[0].v;
      }));
    }catch(e){return json(400,{code:e.code,message:e.message,details:e.detail});}
  }
  return {db,env,oauth,handle:req=>handle(req,env,fetcher)};
}
