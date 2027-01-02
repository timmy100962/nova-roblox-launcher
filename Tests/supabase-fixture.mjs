// Runs the real migration and Edge Function against an in-process Postgres, with Roblox and Supabase's HTTP layer faked.
import { readFileSync, readdirSync } from 'node:fs';
import { createRequire } from 'node:module';
import { pathToFileURL } from 'node:url';
import path from 'node:path';
import { handle } from '../Resources/Social/Supabase/supabase/functions/nova-social/handler.js';

const migrations=new URL('../Resources/Social/Supabase/supabase/migrations/',import.meta.url);
export const secret='sb_secret_test';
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
  const env={ROBLOX_API_KEY:'roblox_key_test',SUPABASE_URL:'https://project.test',SUPABASE_SECRET_KEYS:JSON.stringify({default:secret})};
  const json=(status,data)=>new Response(JSON.stringify(data),{status});
  async function fetcher(url,init){
    const byID=url.match(/^https:\/\/users\.roblox\.com\/v1\/users\/([0-9]+)$/);
    if(byID){
      const p=Object.values(roblox).find(p=>String(p.id)===byID[1]);
      return p?json(200,p):json(404,{errors:[{code:3}]});
    }
    const bio=url.match(/^https:\/\/apis\.roblox\.com\/cloud\/v2\/users\/([0-9]+)$/);
    if(bio){
      if(init.headers['x-api-key']!=='roblox_key_test')return json(401,{errors:[{message:'Invalid API Key'}]});
      const p=Object.values(roblox).find(p=>String(p.id)===bio[1]);
      // Roblox leaves "about" out when it is empty or hidden from everyone.
      return p?json(200,{id:bio[1],name:p.name,displayName:p.displayName,...(p.about?{about:p.about}:{})}):json(404,{});
    }
    const body=JSON.parse(init.body);
    if(url==='https://users.roblox.com/v1/usernames/users'){
      const p=roblox[body.usernames[0].toLowerCase()];
      return json(200,{data:p?[p]:[]});
    }
    const name=url.replace(env.SUPABASE_URL+'/rest/v1/rpc/','');
    if(!['nova_social','nova_signin','nova_people','nova_playing'].includes(name))throw Error('Unexpected request '+url);
    if(init.headers.apikey!==secret||init.headers.Authorization)return json(401,{message:'Invalid JWT'});
    try{
      return json(200,await db.transaction(async tx=>{
        await tx.exec('set local role service_role');
        // Like Supabase, pass the arguments by name.
        const args=Object.entries(body);
        const list=args.map(([k,v],i)=>k+'=>$'+(i+1)+(v!==null&&typeof v==='object'?'::jsonb':'')).join(',');
        return (await tx.query(`select public.${name}(${list}) as v`,args.map(([,v])=>v!==null&&typeof v==='object'?JSON.stringify(v):v))).rows[0].v;
      }));
    }catch(e){return json(400,{code:e.code,message:e.message,details:e.detail});}
  }
  return {db,env,fetcher,handle:req=>handle(req,env,fetcher)};
}
