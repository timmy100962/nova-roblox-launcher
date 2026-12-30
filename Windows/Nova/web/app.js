'use strict';
const host=window.chrome.webview,isHud=location.search==='?hud';
const waiting=new Map(),icons=new Map(),lives=new Set();
let state,current,number=0,noticeTimer;

function ask(action,extra={}){return new Promise((resolve,reject)=>{waiting.set(++number,{resolve,reject});host.postMessage({id:number,action,...extra});});}
host.addEventListener('message',({data})=>{
  if(data.id){const w=waiting.get(data.id);waiting.delete(data.id);if(data.error)w?.reject(Error(data.error));else w?.resolve(data.result);}
  else if(data.state)update(data.state);
  else if(data.page)go(data.page);
});
function notice(text){$('notice').textContent=text||'';clearTimeout(noticeTimer);noticeTimer=setTimeout(()=>notice(''),4500);if(!text)clearTimeout(noticeTimer);}
// Does something and says so, or says why it didn't work.
const act=(action,extra,done)=>ask(action,extra).then(r=>{if(done)notice(done);return r;},e=>notice(e.message));

const $=id=>document.getElementById(id);
function el(tag,props={},...kids){const n=document.createElement(tag);
  for(const [k,v] of Object.entries(props)){if(v===undefined||v===null)continue;if(k in n&&k!=='list')n[k]=v;else n.setAttribute(k,v);}
  n.append(...kids.flat(9).filter(k=>k!==undefined&&k!==null&&k!==false));return n;}
const button=(text,onclick,className='',props={})=>el('button',{type:'button',className,onclick,...props},text);
const row=(...kids)=>el('div',{className:'row'},kids),stack=(...kids)=>el('div',{className:'stack'},kids);
const panel=(title,...kids)=>el('section',{className:'panel'},title&&el('h2',{},title),kids);
const text=(t,className='muted')=>el('p',{className},t);
const choice=(label,options,now,pick)=>el('div',{className:'choice',role:'group','aria-label':label},options.map(o=>button(String(o.name??o),()=>pick(o.value??o),'',{'aria-pressed':String((o.value??o)===now)})));
const slot=(label,node)=>el('label',{},label,node);

// A part of the page that is drawn again when its own piece of the state changes. Boxes you type in stay outside, so nothing you type is lost.
function live(pick,draw){
  const box=el('div',{className:'live'});let last;
  const refresh=()=>{
    const data=pick(state),now=JSON.stringify(data)??'';if(now===last)return;last=now;
    const buttons=()=>[...box.querySelectorAll('button,input,select')],at=buttons().indexOf(document.activeElement);
    box.replaceChildren(...[draw(data)].flat(9).filter(Boolean));if(at>=0)buttons()[at]?.focus();
  };
  refresh();lives.add({box,refresh});return box;
}
function update(next){
  if(next.live.store)document.querySelector('[data-page=mods]')?.remove(); // The Microsoft Store version has no Roblox Mods.
  state=next;const style=document.documentElement.style,t=state.theme;
  for(const [name,color] of [['accent',t.accent],['second',t.second],['bg',t.background],['surface',t.surface]])style.setProperty('--'+name,color);
  const [r,g,b]=[1,3,5].map(i=>parseInt(t.accent.slice(i,i+2),16));style.setProperty('--on-accent',r*.3+g*.59+b*.11>125?'#0d0b16':'#fff');
  if(!current)go(isHud?'quick':'home');
  if(isHud)document.body.classList.toggle('open',state.hud.open);
  for(const l of lives)if(l.box.isConnected)l.refresh();else lives.delete(l);
}

// Roblox's own game pictures. A letter shows until one arrives.
function art(game,...kids){
  const box=el('div',{className:'art'},(game.name||'?').slice(0,1).toUpperCase(),kids),put=()=>{const url=icons.get(game.place);if(url)box.prepend(el('img',{src:url,alt:'',onerror(){this.remove();}}));};
  if(icons.has(game.place))put();else loadIcon(game.place).then(put);return box;
}
let batch;
function loadIcon(place){
  batch??={ids:new Set(),done:new Promise(r=>setTimeout(()=>{const ids=[...batch.ids];batch=undefined;ask('icons',{ids}).then(found=>{for(const id of ids)if(found[id])icons.set(id,found[id]);},()=>{}).then(r);},30))};
  batch.ids.add(place);return batch.done;
}

const byPlayed=games=>games.filter(g=>g.played).sort((a,b)=>b.played.localeCompare(a.played));
const play=g=>act('play',{id:g.id},'Opening '+g.name+'…');
const join=s=>act('join',{place:s.place,server:s.server,name:s.name},'Opening server…');
function gameCard(g,editing){
  return el('article',{className:'card'},
    art(g,button(g.favorite?'★':'☆',()=>act('favorite',{id:g.id}),'',{'aria-pressed':String(g.favorite),'aria-label':'Favorite '+g.name,title:'Favorite'})),
    el('div',{className:'body'},el('h3',{className:'clip',title:g.name},g.name),!isHud&&el('small',{},g.link?'Private server':'Place '+g.place),
      row(button('Play',()=>play(g),'primary grow'),editing&&button('Edit',()=>editing(g))),
      editing&&row(button('Game page',()=>act('openPage',{id:g.id}),'quiet'),button('Remove',()=>{if(confirm('Remove '+g.name+' from your library?'))act('deleteGame',{id:g.id},'Removed.');},'quiet'))));
}

const pages={
  home(){
    return [
      live(s=>[byPlayed(s.games)[0]||s.games.find(g=>g.favorite)||s.games[0],s.lastServer,s.live.roblox],([g,last,roblox])=>{
        const hero=el('section',{className:'hero'},el('small',{},g?.played?'Play again':'Ready to play?'),el('h1',{},g?g.name:'Add your first game'),
          row(g?button('Play',()=>play(g),'primary'):button('Open Library',()=>go('library'),'primary'),last&&button('Rejoin last server',()=>join(last))),
          !roblox&&row(text("Roblox isn't installed on this PC yet."),button('Get Roblox',()=>act('open',{what:'roblox'}))));
        if(g){const put=()=>{const url=icons.get(g.place);if(url)hero.append(el('img',{src:url,alt:'',onerror(){this.remove();}}));};icons.has(g.place)?put():loadIcon(g.place).then(put);}
        return hero;}),
      el('h2',{},'Favorites'),
      live(s=>s.games.filter(g=>g.favorite),games=>games.length?el('div',{className:'cards'},games.map(g=>gameCard(g))):text('Press the star on a game in Library to see it here.')),
      live(s=>byPlayed(s.games).slice(0,6),games=>games.length&&[el('h2',{},'Recent'),el('div',{className:'cards'},games.map(g=>gameCard(g)))])
    ];
  },
  library(){
    let editing=null;
    const name=el('input',{type:'text',maxLength:70,placeholder:'My favorite game'}),place=el('input',{type:'text',placeholder:'https://www.roblox.com/games/…'}),link=el('input',{type:'text',placeholder:'Only for a private server'});
    const title=el('h2',{}),save=button('',async()=>{
      try{await ask('saveGame',{...(editing&&{id:editing.id}),name:name.value,place:place.value,link:link.value});notice('Game saved.');edit(null);}catch(e){notice(e.message);}
    },'primary'),cancel=button('Cancel',()=>edit(null));
    function edit(g){editing=g;title.textContent=g?'Edit '+g.name:'Add a game';save.textContent=g?'Save':'Add game';cancel.hidden=!g;name.value=g?.name||'';place.value=g?.place||'';link.value=g?.link||'';if(g){$('page').scrollTo({top:0});name.focus();}}
    edit(null);
    const find=el('input',{type:'search',placeholder:'Search your games','aria-label':'Search your games'}),grid=el('div',{className:'cards'});
    const list=live(s=>s.games,games=>{const show=()=>grid.replaceChildren(...games.filter(g=>g.name.toLowerCase().includes(find.value.trim().toLowerCase())).map(g=>gameCard(g,edit)));find.oninput=show;show();return grid;});
    return [el('h1',{},'Library'),el('section',{className:'panel'},title,el('div',{className:'fields'},slot('Name',name),slot('Game link or place ID',place),slot('Private server link',link)),row(save,cancel)),find,list];
  },
  servers(){
    const place=el('input',{type:'text',placeholder:'Game link or place ID','aria-label':'Game link or place ID'}),results=stack();let cursor,name='';
    const line=s=>el('div',{className:'item'},el('div',{className:'grow'},el('div',{className:'clip'},s.location||s.name||'Server '+s.server.slice(0,8)),el('small',{},s.max?`${s.playing}/${s.max} players${s.ping?` · ${Math.round(s.ping)} ms`:''}`:'Place '+s.place)),
      live(st=>st.saved.some(x=>x.server===s.server),on=>button(on?'★':'☆',()=>act('saveServer',s),'quiet',{title:on?'Remove from saved':'Save','aria-label':'Save server','aria-pressed':String(on)})),button('Join',()=>join(s),'primary'));
    async function search(more){
      try{
        if(!more){results.replaceChildren(text('Looking for servers…'));cursor=undefined;}
        const region=where.value,found=await ask(region?'regional':'servers',{place:place.value,region,cursor}),id=found.place;
        name=state.games.find(g=>g.place===id)?.name||'Place '+id;cursor=found.cursor;
        const lines=found.servers.map(s=>line({place:id,server:s.id,name,playing:s.playing,max:s.maxPlayers,ping:s.ping,location:s.location}));
        if(more)results.lastChild.replaceWith(...lines);else results.replaceChildren(...(lines.length?lines:[text('No servers found. Try again or pick another region.')]));
        if(cursor)results.append(button('Show more',()=>search(true)));
      }catch(e){if(more)notice(e.message);else results.replaceChildren(text(e.message));}
    }
    place.onkeydown=e=>{if(e.key==='Enter')search();};
    const where=el('select',{'aria-label':'Region'},el('option',{value:''},'All regions'),state.options.regions.map(r=>el('option',{},r)));where.disabled=!state.regionLookup;
    const consent=el('input',{type:'checkbox',checked:state.regionLookup,onchange(){act('regionLookup',{on:this.checked});where.disabled=!this.checked;if(!this.checked)where.value='';}});
    const saved=(title,pick)=>live(pick,list=>list.length&&panel(title,list.map(line)));
    return [el('h1',{},'Servers'),panel('',row(el('div',{className:'grow'},place),button('Find servers',()=>search(),'primary')),
        live(s=>s.games.slice(0,isHud?4:8),games=>row(games.map(g=>button(g.name,()=>{place.value=g.place;search();},'quiet')))),
        !isHud&&row(el('div',{className:'grow'},where),el('label',{className:'check grow'},consent,'Look up regions with RoValra')),
        !isHud&&el('small',{},'Roblox does not say where its servers are. If you turn this on, the RoValra service gets the place ID, the region and your internet address.'),results),
      saved('Saved servers',s=>s.saved),saved('Recent servers',s=>s.history)];
  },
  chat(){return el('iframe',{src:state.live.chat,title:'Nova Chat',allow:'microphone; clipboard-write'});},
  shaders(){
    const strength=el('input',{type:'range',min:0,max:1,step:.05,value:state.shader.strength,'aria-label':'Strength',onchange(){act('shader',{strength:+this.value});}});
    const color=(key)=>el('input',{type:'color',value:state.home[key].toLowerCase(),onchange(){act('home',{[key]:this.value});}});
    const details={'Off':'Roblox as it is','Deep Shadows':'Dark corners and edges','Everything Glass':'Smooth and polished with bright edges','Cinematic':'Movie colors and contrast','Golden Hour':'Warm sunset glow','Moonlight':'Cool, dark night','Vivid':'Sharper with stronger colors'};
    return [el('h1',{},'Shaders'),
      panel('Game look',!isHud&&text('Works in every game. The Roblox home page and menus are left alone.'),
        live(s=>s.shader.look,now=>el('div',{className:'cards'},state.options.looks.map(look=>button('',()=>act('shader',{look}),'look',{'aria-pressed':String(look===now)})).map((b,i)=>{const look=state.options.looks[i];
          b.append(el('img',{src:'looks/'+look.toLowerCase().replaceAll(' ','-')+'.jpg',alt:''}),el('div',{},el('strong',{},look),!isHud&&el('small',{},details[look])));return b;}))),
        slot('Strength',strength),live(s=>s.live.shader,message=>message&&text(message)),
        !isHud&&el('small',{},'A look starts once you move or look around, because that is how Nova tells the game from its menus. Big menus may look a bit different.')),
      panel('Roblox background',!isHud&&text('Changes what is behind your games and friends on the Roblox home page.'),
        live(s=>s.home.style,now=>choice('Background',state.options.styles,now,style=>act('home',{style}))),
        live(s=>s.home.style,style=>[style!=='Original'&&style!=='Image'&&row(slot('Color',color('color')),style==='Gradient'&&slot('Second color',color('second'))),
          style==='Image'&&row(button('Choose a picture…',()=>act('homeImage')))])),
      !isHud&&panel('How it works',text('Nova films only the Roblox window on your PC and draws the new look on top. Nothing is saved or sent, and Roblox itself is not changed.'))];
  },
  mods(){
    const pick=(kind,label,own)=>live(s=>s.mods[kind],now=>row(el('div',{className:'grow'},slot(label,el('select',{onchange(){act('mods',{[kind]:this.value});}},['Original',...state.options.mods[kind],now==='My file'&&now].filter(Boolean).map(n=>el('option',{selected:n===now},n))))),own&&button(own,()=>act('modFile',{kind}))));
    return [el('h1',{},'Roblox Mods'),
      panel('Pick your mods',pick('font','Font','My own font…'),pick('cursor','Mouse pointer','My own PNG…'),pick('sound','Death sound','My own OGG…'),pick('texture','Loading picture and grids')),
      panel('Your Roblox copy',text('Nova makes a separate copy of Roblox with your mods. The Roblox you installed is not changed.'),
        live(s=>s.live.mods,m=>m&&[row(button(m.busy?'Building…':'Build my copy',()=>act('modBuild'),'primary',{disabled:m.busy}),m.ready&&button('Open it',()=>act('modOpen')),m.built&&!m.busy&&button('Delete the copy',()=>{if(confirm('Delete your modded copy? Nova then opens your normal Roblox.'))act('modRemove');},'quiet')),m.message&&text(m.message)]),
        el('small',{},'Close Roblox before you build or open the copy. Build again after you change a mod or when Roblox updates. Roblox does not support changed copies and may stop them from working. Games with their own fonts or sounds keep those.'))];
  },
  circle(){
    return [el('h1',{},'AFK Circle'),panel('',!isHud&&text('Walks your character in a circle with the W, A, S and D keys while Roblox is in front.'),
      live(s=>s.circle,c=>[slot('Speed',choice('Speed',state.options.speeds,c.speed,speed=>act('circle',{speed}))),slot('Stop after',choice('Stop after',state.options.times.map(m=>({name:m+' min',value:m})),c.minutes,minutes=>act('circle',{minutes})))]),
      live(s=>s.live.walk,w=>[row(w.active?button('Stop',()=>act('circleStop'),'primary'):button('Start',()=>act('circleStart'),'primary'),w.left>0&&el('strong',{},Math.floor(w.left/60)+':'+String(w.left%60).padStart(2,'0'))),text(w.message)]),
      el('small',{},'After you press Start, click the game within 30 seconds. Press Ctrl + Alt + X or leave Roblox to stop.')),
      !isHud&&panel('Before you start',text("Close chat and menus first. Roblox can still disconnect idle players. Check the game's rules before you use this, because it may put your account at risk."))];
  },
  daily(){
    return [el('h1',{},'Daily Games'),live(s=>[s.daily.completed.length,s.daily.streak],([done,streak])=>text(`${done} of 3 done · ${streak} day streak · new puzzles at midnight`)),
      live(s=>s.daily.puzzles,puzzles=>puzzles.map((p,index)=>{
        const guess=el('input',{type:'text',placeholder:'Your answer','aria-label':'Answer for '+p.title}),said=text(''),check=async()=>{if(!guess.value.trim())return;const ok=await act('daily',{index,guess:guess.value});if(ok===false)said.textContent='Try again.';};
        guess.onkeydown=e=>{if(e.key==='Enter')check();};
        return panel(p.title,el('p',{},p.prompt),live(s=>s.daily.completed.includes(index),done=>done?el('strong',{},'✓ Done'):[guess,row(button('Check',check,'primary'),button('Hint',()=>{said.textContent=p.hint;})),said]));}))];
  },
  hud(){
    return [el('h1',{},'Game HUD'),panel('',text('A small Nova panel on top of Roblox. Click its bar to open it for quick join, servers, AFK Circle, shaders, notes and chat.'),
      live(s=>s.hud,h=>[el('label',{className:'check'},el('input',{type:'checkbox',checked:h.enabled,onchange(){act('hud',{enabled:this.checked});}}),'Show the HUD while Roblox is in front'),
        slot('Corner',choice('Corner',[['topLeft','Top left'],['topRight','Top right'],['bottomLeft','Bottom left'],['bottomRight','Bottom right']].map(([value,name])=>({value,name})),h.corner,corner=>act('hud',{corner})))]),
      el('small',{},'Nova has to stay open. If Roblox is in fullscreen and you can\'t see the HUD, press Alt + Enter or F11 in Roblox.'))];
  },
  appearance(){
    return [el('h1',{},'Appearance'),panel('Themes',live(s=>s.theme.name,now=>el('div',{className:'row'},state.options.themes.map(t=>button('',()=>act('theme',{name:t.name}),t.name===now?'primary':'')).map((b,i)=>{const t=state.options.themes[i];
        const dot=el('span',{className:'swatch'});dot.style.background=`linear-gradient(135deg,${t.accent},${t.second})`;b.append(row(dot,t.name));return b;})))),
      panel('Your own colors',live(s=>s.theme,t=>row([['accent','Main color'],['second','Second color'],['background','Background']].map(([key,label])=>slot(label,el('input',{type:'color',value:t[key].toLowerCase(),onchange(){act('theme',{[key]:this.value});}}))))))];
  },
  guide(){
    return [el('h1',{},'Guide'),
      panel('Get started',el('ol',{},['Install Roblox and sign in there. Nova never asks for your Roblox password.','Add games in Library, then press Play.','Pick a look in Shaders and join a game.','Keep Nova open while you play to use the HUD.'].map(t=>el('li',{},t)))),
      panel('Good to know',text('Nova is an independent project. Roblox does not make, approve or support it.'),text('Nova does not change Roblox or put anything inside it.'),
        row(button('Discord server',()=>act('open',{what:'discord'})),button('Code on GitHub',()=>act('open',{what:'github'}))),el('small',{},'Nova Launcher '+state.live.version+' for Windows'))];
  },
  quick(){
    return [live(s=>[byPlayed(s.games)[0],s.lastServer],([g,last])=>(g||last)&&stack(g&&button('Join '+g.name,()=>play(g),'primary'),last&&button('Rejoin last server',()=>join(last)))),
      live(s=>s.games.filter(g=>g.favorite).slice(0,10),games=>games.length?el('div',{className:'cards'},games.map(g=>gameCard(g))):text('Add favorites in Nova\'s Library.')),button('Open Nova',()=>act('show',{page:'home'}),'quiet')];
  },
  notes(){
    const box=el('input',{type:'text',maxLength:300,placeholder:'Write a note and press Enter','aria-label':'New note',onkeydown(e){if(e.key==='Enter'&&this.value.trim()){act('note',{text:this.value});this.value='';}}});
    return [box,live(s=>s.notes,notes=>notes.map(n=>el('div',{className:'item'+(n.done?' done':'')},el('input',{type:'checkbox',checked:n.done,'aria-label':'Done',onchange(){act('note',{id:n.id,done:this.checked});}}),el('span',{className:'grow'},n.text),button('✕',()=>act('note',{id:n.id,delete:true}),'quiet',{'aria-label':'Delete note'}))))];
  }
};

const icon={home:'M3 11l9-8 9 8M5 9.5V21h14V9.5',chat:'M4 4h16v12H10l-5 4v-4H4z',library:'M4 4h7v7H4zM13 4h7v7h-7zM4 13h7v7H4zM13 13h7v7h-7z',servers:'M4 4h16v6H4zM4 14h16v6H4zM8 7h0M8 17h0',shaders:'M12 3v18M12 3a9 9 0 100 18 9 9 0 000-18M12 8l7-2M12 13h9M12 18l6-1',
  mods:'M4 8h5a2.5 2.5 0 115 0h6v5a2.5 2.5 0 100 5v3H4z',circle:'M20 12a8 8 0 11-3-6M20 3v4h-4',daily:'M4 6h16v14H4zM4 10h16M8 3v4M16 3v4',hud:'M3 5h18v14H3zM14 8h4v4h-4z',appearance:'M12 3a9 9 0 100 18c2 0 2-2 1-3s0-3 2-3h3a3 3 0 003-3c0-5-4-9-9-9M8 10h0M12 7h0M16 9h0',guide:'M5 4h11a3 3 0 013 3v13H8a3 3 0 01-3-3zM9 9h6'};
const tabs=isHud?[['quick','Quick'],['servers','Servers'],['circle','AFK'],['shaders','Shaders'],['notes','Notes'],['chat','Chat']]
  :[['home','Home'],['chat','Chat'],['library','Library'],['servers','Servers'],['shaders','Shaders'],['mods','Roblox Mods'],['circle','AFK Circle'],['daily','Daily Games'],['hud','Game HUD'],['appearance','Appearance'],['guide','Guide']];
function svg(path){const ns='http://www.w3.org/2000/svg',s=document.createElementNS(ns,'svg'),p=document.createElementNS(ns,'path');s.setAttribute('viewBox','0 0 24 24');s.setAttribute('aria-hidden','true');p.setAttribute('d',path);s.append(p);return s;}
function go(name){
  if(!pages[name]||!state)return;
  current=name;const page=$('page'),full=name==='chat';page.className=full?'full':'';
  page.replaceChildren(...[pages[name]()].flat(9).filter(Boolean));page.scrollTop=0;
  for(const b of document.querySelectorAll('#nav [data-page]'))if(b.dataset.page===name)b.setAttribute('aria-current','page');else b.removeAttribute('aria-current');
}
const links=tabs.map(([name,label])=>{const b=button('',()=>go(name));b.dataset.page=name;if(!isHud){b.append(svg(icon[name]));b.title=label;}b.append(el('span',{},label));return b;});
if(isHud){
  document.body.classList.add('hud');
  $('nav').append(button('',()=>act('hud',{open:!state.hud.open}),'bar row',{'aria-label':'Open or close the Nova HUD'}),el('div',{className:'tabs'},links));
  $('nav').firstChild.append(el('span',{},'NOVA'),svg('M6 9l6 6 6-6'));
}else $('nav').append(el('div',{className:'brand'},'NOVA ',el('span',{},'LAUNCHER')),...links);
ask('state').then(update,e=>notice(e.message));
