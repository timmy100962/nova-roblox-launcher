'use strict';
// The big window, the HUD (?hud) and the chat button on the game (?chat) are all this page.
const host=window.chrome.webview,mode=location.search.slice(1),isHud=mode==='hud',floats=mode!=='';
const waiting=new Map(),pictures=new Map(),lives=new Set();
let state,current,number=0,noticeTimer;

function ask(action,extra={}){return new Promise((resolve,reject)=>{waiting.set(++number,{resolve,reject});host.postMessage({...extra,action,call:number});});} // Not "id": games, notes and mods have one of their own.
host.addEventListener('message',({data})=>{
  if(data.call){const w=waiting.get(data.call);waiting.delete(data.call);if(data.error)w?.reject(Error(data.error));else w?.resolve(data.result);}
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
const plain=(text,onclick,className='',props={})=>el('button',{type:'button',className,onclick,...props},text);
function button(label,icon,onclick,primary,props={}){const b=plain('',onclick,primary?'primary':'',props);b.append(...[icon&&svg(icon),label&&el('span',{},label)].filter(Boolean));return b;}
const symbol=(icon,label,onclick,className='',props={})=>{const b=plain('',onclick,'symbol '+className,{title:label,'aria-label':label,...props});b.append(svg(icon));return b;};
const row=(...kids)=>el('div',{className:'row'},kids),stack=(...kids)=>el('div',{className:'stack'},kids),grow=()=>el('span',{className:'grow'});
const text=(t,className='muted')=>el('p',{className},t),small=t=>el('p',{className:'small'},t),eyebrow=t=>el('p',{className:'eyebrow'},t);
const title=(label,icon,...kids)=>el('div',{className:'row title'},icon&&svg(icon),el('h2',{},label),kids);
const panel=(head,...kids)=>el('section',{className:'panel'},head,kids);
const line=()=>el('hr');
const choice=(label,options,now,pick,className='')=>el('div',{className:'row'},label&&el('span',{className:'label'},label),el('div',{className:'choice '+className,role:'group','aria-label':label||'Show'},options.map(o=>plain(String(o.name??o),()=>pick(o.value??o),'',{'aria-pressed':String((o.value??o)===now)}))));
const select=(label,options,now,pick,props={})=>el('label',{className:'field'},label&&el('span',{className:'label'},label),el('select',{'aria-label':label,...props,onchange(){pick(this.value);}},options.map(o=>el('option',{value:o.value??o,selected:String(o.value??o)===String(now)},o.name??o))));
const toggle=(label,on,flip,head)=>el('label',{className:'check'+(head?' title':'')},head&&svg(head),head?el('h2',{},label):el('span',{},label),el('input',{type:'checkbox',checked:on,role:'switch',onchange(){flip(this.checked);}}));
function slider(label,min,max,step,value,say,save){
  const shown=el('span',{className:'value'},say(value)),range=el('input',{type:'range',min,max,step,value,'aria-label':label,oninput(){fill();shown.textContent=say(+this.value);},onchange(){save(+this.value);}});
  const fill=()=>range.style.setProperty('--fill',(range.value-min)/(max-min)*100+'%');fill();return el('div',{className:'slider'},el('div',{className:'row'},el('span',{className:'label grow'},label),shown),range);
}
const color=(label,value,save)=>el('div',{className:'row'},el('input',{type:'color',value:value.toLowerCase(),'aria-label':label,onchange(){save(this.value);}}),el('span',{className:'label grow'},label),el('input',{type:'text',className:'hex',value,maxLength:7,spellcheck:false,'aria-label':label+' as a code',onchange(){save(this.value);}}));
const search=(hint,props)=>el('div',{className:'search'},svg('search'),el('input',{type:'search',placeholder:hint,'aria-label':hint,...props}));
// A question or form on top of the page. Gives what `close` was called with, or nothing after Escape.
function sheet(build){return new Promise(done=>{const d=el('dialog',{className:'sheet'}),close=answer=>{d.remove();done(answer);};d.append(...build(close).flat(9).filter(Boolean));d.oncancel=()=>close();document.body.append(d);d.showModal();});}
const sure=(question,message,yes)=>sheet(close=>[el('h2',{},question),text(message),row(grow(),button('Cancel','',()=>close(false)),button(yes,'',()=>close(true),true))]);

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
// A font only loads when something is written in it.
// shortcut: a second font with the same file name shows in its old look until Nova restarts, add a number to the state if that happens to people.
const faces=new Map(),allFonts=()=>[...(state.ownFont?['My file']:[]),...state.fonts,...state.options.mods.font],fontName=name=>name==='My file'?state.ownFont:name;
function font(name){
  const own=name==='My file',key=own?name+' '+state.ownFont.replace(/[^\w ]/g,c=>c.codePointAt(0).toString(16)):name;
  if(!faces.has(key)){faces.set(key,`"Nova ${key}"`);document.fonts.add(new FontFace('Nova '+key,`url("${own?'own/font.ttf?'+encodeURIComponent(state.ownFont):`fonts/${encodeURIComponent(name)}.ttf`}")`));}
  return faces.get(key);
}
function update(next){
  state=next;const style=document.documentElement.style,t=state.theme,w=state.window;
  for(const [name,value] of [['accent',t.accent],['second',t.second],['bg',t.background],['surface',t.surface]])style.setProperty('--'+name,value);
  if(t.font)style.setProperty('--font',font(t.font));else style.removeProperty('--font');
  const back={'Solid color':w.color,'Gradient':`linear-gradient(135deg,${w.color},${w.second})`,'Image':`url("window.jpg?${w.picture}") center/cover ${t.background}`}[w.style];
  if(back&&!floats)style.setProperty('--back',back);else style.removeProperty('--back');
  document.body.classList.toggle('compact',state.layout.compact);if(!floats)document.body.dataset.nav=state.layout.nav;
  if(!current)go(isHud?'quick':mode==='chat'?'panel':'home');
  if(floats)document.body.classList.toggle('open',mode==='chat'?state.chat.open:state.hud.open);
  badges();if(!floats)falling(state.extras.falling);
  for(const l of lives)if(l.box.isConnected)l.refresh();else lives.delete(l);
}

// Roblox's own game pictures. A letter shows until one arrives.
function art(game,...kids){
  const box=el('div',{className:'art'},(game.name||'?').slice(0,1).toUpperCase(),kids),put=()=>{const url=pictures.get(game.place);if(url)box.prepend(el('img',{src:url,alt:'',onerror(){this.remove();}}));};
  if(state.layout.pictures){if(pictures.has(game.place))put();else loadPicture(game.place).then(put);}return box;
}
let batch;
function loadPicture(place){
  batch??={ids:new Set(),done:new Promise(r=>setTimeout(()=>{const ids=[...batch.ids];batch=undefined;ask('icons',{ids}).then(found=>{for(const id of ids)if(found[id])pictures.set(id,found[id]);},()=>{}).then(r);},30))};
  batch.ids.add(place);return batch.done;
}

const byPlayed=games=>games.filter(g=>g.played).sort((a,b)=>b.played.localeCompare(a.played));
const play=g=>act('play',{id:g.id},'Opening '+g.name+'…'),join=s=>act('join',{place:s.place,server:s.server,name:s.name},'Opening server…');
// The game you're in.
const playingNow=()=>live(s=>[s.playing,s.playing&&s.playTime[s.playing.place],s.extras.place&&s.extras.where],([g,time,where])=>g&&el('div',{className:'row playing'},art(g),el('div',{className:'grow'},el('small',{className:'accent'},'Playing now'),el('strong',{className:'clip'},g.name),(time||where)&&el('small',{},[time&&'Played '+playTime(time),where].filter(Boolean).join(' · ')))));
const favorite=g=>symbol(g.favorite?'starred':'star','Favorite '+g.name,()=>act('favorite',{id:g.id}),g.favorite?'gold':'',{'aria-pressed':String(g.favorite)});
const filters={All:games=>games,Favorites:games=>games.filter(g=>g.favorite),Recent:byPlayed};
// The filter, the search box and the games. `card` draws one.
function collection(card,looks,holder){
  let filter='All';const find=search('Search games',{oninput(){draw();}}),grid=el('div'),picker=el('div');
  const draw=()=>{
    picker.replaceChildren(choice(looks?'':'Games',Object.keys(filters),filter,f=>{filter=f;draw();},looks));
    const games=filters[filter](state.games).filter(g=>g.name.toLowerCase().includes(find.lastChild.value.trim().toLowerCase()));grid.className=holder?.()||'cards';
    grid.replaceChildren(...(games.length?games.map(card):[text('No games match this view. Add a game or change the filter.')]));
  };
  return [el('div',{className:'row between'},picker,find),live(s=>[s.games,s.layout.pictures,s.layout.list,s.playTime],()=>{draw();return grid;})];
}
const editGame=g=>sheet(close=>{
  const name=el('input',{type:'text',maxLength:70,placeholder:'Optional display name',value:g?.name||''}),place=el('input',{type:'text',placeholder:'https://www.roblox.com/games/…',value:g?.place||''}),link=el('input',{type:'text',placeholder:'https://www.roblox.com/share?…',value:g?.link||''}),wrong=text('','bad');
  const save=()=>ask('saveGame',{...(g&&{id:g.id}),name:name.value,place:place.value,link:link.value}).then(()=>{close();notice('Game saved.');},e=>{wrong.textContent=e.message;});
  const slot=(label,box)=>{box.onkeydown=e=>{if(e.key==='Enter')save();};return el('label',{className:'slot'},label,box);};
  return [eyebrow('Game library'),el('h1',{},g?'Edit game':'Add a game'),text('Save a Roblox experience to your launch deck.'),slot('Game name',name),slot('Roblox game link or place ID',place),slot('Private server link · optional',link),wrong,row(grow(),button('Cancel','',()=>close()),button('Save game','check',save,true))];
});
function menu(anchor,items){
  const box=el('div',{className:'menu',popover:'auto'},items.map(([label,icon,go])=>button(label,icon,()=>{box.hidePopover();go();})));document.body.append(box);box.ontoggle=e=>{if(e.newState==='closed')box.remove();};
  const at=anchor.getBoundingClientRect();box.style.right=innerWidth-at.right+'px';box.showPopover();box.style.top=Math.min(at.bottom+6,innerHeight-box.offsetHeight-8)+'px';
}
const more=g=>symbol('more','More for '+g.name,e=>menu(e.currentTarget,[['Edit game','settings',()=>editGame(g)],['View on Roblox','out',()=>act('openPage',{id:g.id})],['Remove','trash',async()=>{if(await sure(`Remove ${g.name}?`,'This takes the game out of your library.','Remove'))act('deleteGame',{id:g.id},'Removed.');}]]),'accent');

// Tiles that pick something. `make` gives the picture.
const tile=(on,pick,className,...kids)=>{const b=plain('',pick,'tile '+className,{'aria-pressed':String(on)});b.append(...kids.flat(9).filter(Boolean));return b;};
const file=name=>name.toLowerCase().replaceAll(' ','-')+'.jpg';
const lookTiles=()=>live(s=>s.shader.look,now=>el('div',{className:'tiles looks'},state.options.looks.map(look=>tile(look===now,()=>act('shader',{look}),'',el('img',{src:'looks/'+file(look),alt:''}),el('strong',{},look),!isHud&&small(details.look[look])))));
const skyTiles=()=>live(s=>[s.mods.sky,s.packs.some(p=>p.on&&p.kinds.includes('sky'))],([now,mod])=>el('div',{className:'tiles looks'},['Original',...state.options.mods.sky].map(sky=>tile(sky===now,()=>act('mods',{sky}),'',sky==='Original'?el('div',{className:'plainsky'}):el('img',{src:'skies/'+file(sky),alt:''}),el('strong',{},sky!=='Original'?sky:mod?'From your mod':"Roblox's own")))));
const crossTiles=()=>live(s=>[s.crosshair.shape,s.crosshair.color,s.crosshair.outline],([now,c,outline])=>el('div',{className:'tiles shapes'},state.options.shapes.map(shape=>tile(shape===now,()=>act('crosshair',{shape,enabled:true}),'',el('img',{src:`crosshair.png?shape=${encodeURIComponent(shape)}&color=${encodeURIComponent(c)}&outline=${outline}`,alt:''}),el('strong',{},shape)))));
const arrow=c=>{const s=svg('cursor');s.setAttribute('viewBox','0 0 64 64');s.firstChild.setAttribute('d','M7 7L12 54 24 41 34 59 42 54 32 37 53 34z');s.firstChild.setAttribute('class','arrow');s.firstChild.style.fill=c;return s;};
const cursorTiles=()=>live(s=>[s.mods.cursor,s.mods.arrow],([now,c])=>el('div',{className:'tiles shapes'},
  tile(now==='Colored arrow',()=>act('mods',{cursor:'Colored arrow'}),'',arrow(c),el('strong',{},'Colored arrow')),state.options.mods.cursor.map(name=>tile(name===now,()=>act('mods',{cursor:name}),'',el('img',{src:`cursors/${encodeURIComponent(name)}.png`,alt:''}),el('strong',{},name)))));
const underWorks=()=>{const b=el('span',{className:'works'},svg('hammer'),'Under works');return b;};
const warning="Nova will copy Roblox and replace selected assets. The copy loses Roblox's own signature, and your installed Roblox stays as it is. Roblox warns that modified clients may lead to account action. Studio is the supported option for your own games.";
const build=async open=>{if(state.live.mods?.built||await sure('Build a separate Roblox copy?',warning,'Build copy'))act('modBuild',{open});};
// One button for what comes next: build the copy, or open it when it already has everything.
const nextStep=()=>live(s=>s.live.mods,m=>m&&[row(m.fresh?button('Launch Roblox','play',()=>act('modOpen'),true,{disabled:m.busy}):button(m.busy?'Building…':'Build and open Roblox','play',()=>build(true),true,{disabled:m.busy})),m.message&&text(m.message,m.failed?'bad':'good')]);

// Pictures or colors behind something: the Roblox home page, its loading screen, or Nova's own window.
function backdrop(action,pick,first){
  const save=extra=>act(action,extra);
  return live(pick,h=>[select('Background',state.options.styles.map(s=>({value:s,name:s==='Original'?first:s})),h.style,style=>style==='Image'&&!h.picture?act('homeImage',{kind:action}):save({style})),
    h.style==='Solid color'&&color('Color',h.color,c=>save({color:c})),h.style==='Gradient'&&[color('First color',h.color,c=>save({color:c})),color('Second color',h.second,c=>save({second:c}))],
    h.style==='Image'&&row(button('Choose image','photo',()=>act('homeImage',{kind:action}))),
    h.style!=='Original'&&(()=>{const box=el('div',{className:'backdrop'});box.style.background=h.style==='Image'?`url("${action}.jpg?${h.picture}") center/cover`:h.style==='Gradient'?`linear-gradient(135deg,${h.color},${h.second})`:h.color;return box;})()]);
}

// One server in a list.
const server=(s,first,second)=>el('div',{className:'item'},el('div',{className:'grow'},el('div',{className:'clip'},first),el('small',{},second)),
  live(st=>st.saved.some(x=>x.server===s.server),on=>symbol(on?'starred':'star',on?'Remove from saved':'Save this server',()=>act('saveServer',s),on?'gold':'',{'aria-pressed':String(on)})),button('Join','play',()=>join(s),false,{disabled:s.max>0&&s.playing>=s.max}));
function finder(){
  const place=el('input',{type:'text',placeholder:'Roblox place ID or game link','aria-label':'Roblox place ID or game link',value:(byPlayed(state.games)[0]||state.games[0])?.place||''}),results=el('div',{className:'stack',hidden:true}),said=text('');let cursor,region='';
  async function find(next){
    said.textContent=next?'':'Searching…';
    try{
      const found=await ask(region?'regional':'servers',{place:place.value,region,cursor:next?cursor:undefined}),id=found.place,name=state.games.find(g=>g.place===id)?.name||'Place '+id;cursor=found.cursor;said.textContent='';
      const lines=found.servers.map(s=>server({place:id,server:s.id,name,playing:s.playing,max:s.maxPlayers},s.location||'Public server',`${s.playing}/${s.maxPlayers} players · ${s.id.slice(0,8)}`));
      if(next)results.lastChild.remove();else results.replaceChildren(title('Server results','layers'));results.hidden=false;results.append(...lines);
      if(!lines.length&&!next)results.append(text('No servers found. Try again or pick another region.'));if(cursor)results.append(row(button('Load more','',()=>find(true))));
    }catch(e){said.textContent=e.message;}
  }
  place.onkeydown=e=>{if(e.key==='Enter')find();};
  const from=!isHud&&live(s=>s.games,games=>select('',[{value:'',name:'Choose from library'},...games.map(g=>({value:g.place,name:g.name}))],'',v=>{if(v)place.value=v;},{'aria-label':'Choose from library'}));
  const under=el('div',{className:'stack'}),draw=()=>under.replaceChildren(...(region&&!state.regionLookup
    ?[text('Region lookup uses RoValra, a third-party service. It receives the place ID and your network address. Nova does not upload server contributions.'),row(button('Enable region lookup','check',async()=>{if(await sure('Enable region lookup?','When you search by region, Nova contacts apis.rovalra.com with the place ID and requested location. You can disable this anytime.','Enable')){await act('regionLookup',{on:true});draw();}}))]
    :[row(button('Find servers','search',()=>find(),true),state.regionLookup&&!isHud&&button('Disable region lookup','',async()=>{await act('regionLookup',{on:false});draw();}))]));
  const where=select('Region',[{value:'',name:'All public servers'},...state.options.regions],'',v=>{region=v;draw();});draw();
  return [from,place,where,under,said,results];
}

const helpWalk='After arming, switch to the Roblox game within 30 seconds. Press Ctrl + Alt + X or leave Roblox to stop.';
const walk=()=>live(s=>s.live.walk,w=>[row(w.active?button('Stop circle walk','stop',()=>act('circleStop'),true):button('Arm circle walk',isHud?'circle':'play',()=>act('circleStart'),!isHud),w.left>0&&el('strong',{className:'accent'},clock(w.left))),text(w.message,isHud?'muted':'accent')]);
const clock=s=>{s=Math.max(0,Math.floor(s));const h=Math.floor(s/3600),m=Math.floor(s/60)%60;return (h?h+':'+String(m).padStart(2,'0'):m)+':'+String(s%60).padStart(2,'0');};
function notes(){
  const box=el('input',{type:'text',maxLength:300,placeholder:'New note or task','aria-label':'New note or task',onkeydown(e){if(e.key==='Enter')add();}}),add=()=>{if(box.value.trim()){act('note',{text:box.value});box.value='';}};
  return [title('Local notes','notes'),text('Keep a checklist or save game codes on this PC.'),box,row(button('Add note','plus',add)),
    live(s=>s.notes,list=>list.map(n=>el('div',{className:'item'+(n.done?' done':'')},el('input',{type:'checkbox',checked:n.done,'aria-label':'Done',onchange(){act('note',{id:n.id,done:this.checked});}}),el('span',{className:'grow'},n.text),
      symbol('copy','Copy',()=>navigator.clipboard.writeText(n.text).then(()=>notice('Copied.'),()=>notice('Could not copy.'))),symbol('trash','Delete note',()=>act('note',{id:n.id,delete:true})))))];
}
const corners=[['topLeft','Top left'],['topRight','Top right'],['bottomLeft','Bottom left'],['bottomRight','Bottom right']].map(([value,name])=>({value,name}));
const position=()=>live(s=>s.hud,h=>select('Position',h.x==null?corners:[{value:'',name:'Where you dragged it'},...corners],h.x==null?h.corner:'',corner=>corner&&act('hud',{corner})));

// The timers keep running while you look at another tab.
const timers={end:0,rang:false,start:0,before:0,laps:[]};
const elapsed=()=>timers.before+(timers.start?Date.now()-timers.start:0);
function tools(){
  const left=el('strong',{className:'big'}),time=el('strong',{className:'big'},'0:00'),count=stack(),watch=stack(),laps=stack();
  const start=m=>{timers.end=Date.now()+m*60000;draw();},draw=()=>{
    count.replaceChildren(timers.end?row(left,button('Cancel','',()=>{timers.end=0;draw();})):row(...[1,5,10,25].map(m=>button(m+'m','',()=>start(m)))));
    watch.replaceChildren(row(button(timers.start?'Pause':'Start','',()=>{if(timers.start){timers.before=elapsed();timers.start=0;}else timers.start=Date.now();draw();}),button('Lap','',()=>{timers.laps=[elapsed(),...timers.laps].slice(0,5);draw();},false,{disabled:!timers.start}),button('Reset','',()=>{Object.assign(timers,{start:0,before:0,laps:[]});draw();})));
    laps.replaceChildren(...timers.laps.map((l,i)=>el('small',{},`Lap ${timers.laps.length-i} · ${clock(l/1000)}`)));tick();
  };
  const tick=()=>{if(timers.end)left.textContent=clock(Math.ceil((timers.end-Date.now())/1000));else if(left.isConnected)draw();time.textContent=clock(elapsed()/1000);};
  const every=setInterval(()=>time.isConnected?tick():clearInterval(every),250);setTimeout(draw);
  return [title('Music','sound'),music(),line(),title('Party','people'),party(),line(),title('Screenshot','photo'),shots(),line(),title('Session tools','tools'),line(),el('h3',{},'Countdown'),count,line(),el('h3',{},'Stopwatch'),time,watch,laps,line(),el('h3',{},'HUD appearance'),position(),row(button('More HUD settings','settings',()=>act('show',{page:'hud'})))];
}
if(isHud)setInterval(()=>{if(timers.end&&Date.now()>=timers.end){timers.end=0;new Audio('sounds/Digital Blip.ogg').play().catch(()=>{});barText("Time's up!");setTimeout(barText,6000);}else if(timers.end)barText(clock(Math.ceil((timers.end-Date.now())/1000)));else if(document.body.dataset.bar==='clock')barText();},500);
function barText(words){const at=document.querySelector('.bar span');if(!at)return;document.body.dataset.bar=words&&words!=="Time's up!"?'clock':'';at.textContent=words||'Nova HUD';}

// The gallery of fonts and sounds.
function gallery(){
  let tab='Fonts';const box=el('div',{className:'live'}),draw=()=>box.replaceChildren(
    el('div',{className:'row tabs2',role:'group','aria-label':'Fonts or sounds'},['Fonts','Sounds'].map(t=>plain(t,()=>{tab=t;draw();},'',{'aria-pressed':String(t===tab)}))),
    live(s=>[s.mods.font,s.mods.sound,s.ownFont,s.fonts],()=>{const kind=tab.slice(0,-1).toLowerCase(),now=state.mods[kind];
      return el('div',{className:'tiles presets'},(kind==='font'?allFonts():state.options.mods[kind]).map(name=>{
        const top=el('div',{className:'preview'}),label=fontName(name);
        if(kind==='font'){top.textContent='Aa 123';top.style.fontFamily=font(name);top.classList.add('letters');}else top.append(svg(name==='Brick Clatter'?'layers':'sound'));
        return el('article',{className:'tile'+(name===now?' on':'')},top,el('strong',{},label),small(name==='My file'?'Added by you':details[kind][name]||(state.fonts.includes(name)?'From DaFont, for personal use':'Original Nova display font')),
          row(name===now?button('Using','check',()=>act('mods',{[kind]:'Original'}),false,{title:"Press to go back to Roblox's own",'aria-pressed':'true'}):button('Use','',()=>act('mods',{[kind]:name},label+' selected. Build the copy to use it.')),
            kind==='sound'&&symbol('play','Play '+name,()=>new Audio(`sounds/${encodeURIComponent(name)}.ogg`).play().catch(()=>notice('This sound could not be played.')),'round')));}));}));
  draw();return panel(title('Fonts and sounds','font'),text('Pick a font or a sound for Roblox, then build the copy.'),box);
}
// Builds the copy and opens it. It's at the top of every page with something that goes into the copy.
const studio=()=>panel('',eyebrow('Roblox client'),el('h1',{},'Mod Studio'),text('Choose assets for a separate Roblox copy. Close Roblox before opening the copy here or from your library.'),text('Roblox warns that modified clients can lead to account action. Use Studio for supported in-game UI changes.','warn'),
      live(s=>s.live.mods,m=>m&&[row(button(m.busy?'Building…':'Build modded copy','mods',()=>build(false),true,{disabled:m.busy}),m.fresh||!m.built?button('Launch Roblox','play',()=>act('modOpen'),false,{disabled:!m.ready||m.busy}):button('Build and open Roblox','play',()=>build(true),false,{disabled:m.busy}))]),wanted(),
      live(s=>s.live.mods,m=>m&&[m.message&&text(m.message,m.failed?'bad':'good'),text(m.fresh?'Everything you picked is in your copy.':m.built?"What you picked isn't in your copy yet. Press Build and open Roblox.":'Build a copy after choosing your mods.',m.fresh?'good small':'warn small')]));
// The animation that plays over Roblox when it opens.
const opening=()=>panel(title('Opening animation','play'),text("Plays over Roblox every time you open it. You don't need to build a copy. Nova has to be open."),
  live(s=>[s.opening,s.openingPage],([now,page])=>[choice('',state.options.openings,now,style=>act('opening',{style})),now!=='Off'&&[el('iframe',{className:'opening',src:page,title:'Preview of '+now,tabIndex:-1}),small('It uses the colors of your Nova theme. Roblox loads behind it, and it lasts about three seconds.')]]),
  line(),el('span',{className:'label'},"Picture behind Roblox's own loading screen"),backdrop('loading',s=>s.mods.loading,'Original'),small('The picture needs a built copy, and games may show a loading screen of their own.'));
// A pretend blue check next to your name, only on your screen.
function fakeVerify(){
  const name=el('input',{type:'text',maxLength:30,placeholder:'Your name, as Roblox shows it','aria-label':'Your name, as Roblox shows it',value:state.verify.name,onchange(){act('verify',{name:this.value});}});
  return panel(live(s=>s.verify.on,on=>toggle('Fake Verify',on,on=>act('verify',{on,name:name.value}))),text("Puts a pretend blue check next to your name in Roblox. Only you see it, and your account doesn't change. You don't need to build a copy."),name,
    line(),el('div',{className:'row'},[['shownName','Pretend name',30],['robux','Your Robux, as Roblox shows it',20],['shownRobux','Pretend Robux',20]].map(([key,hint,maxLength])=>el('input',{type:'text',maxLength,placeholder:hint,'aria-label':hint,value:state.verify[key],onchange(){act('verify',{[key]:this.value});}}))),
    small("Covers your name and Robux with other words on your own screen. Your Robux don't change. It needs 3 letters or digits to find them, and Nova's screenshots show the real ones."),live(s=>s.live.verify,said=>said&&small(said)),small("It works on the Roblox home page and on the player list in games. The check can lag a little when you scroll. Nova reads the words in the Roblox window on this PC, and nothing is saved or sent. It's just for fun, so don't use it to trick people."));
}
function getMods(){
  const link=el('input',{type:'text',placeholder:'gamebanana.com/mods/566572','aria-label':'Mod link',onkeydown(e){if(e.key==='Enter')get(this.value);},oninput(){install.disabled=!this.value.trim()||state.shop.busy;}}),get=async address=>{if(await act('modFind',{link:address}))link.value='';};
  const install=button('Install','down',()=>get(link.value),true,{disabled:true});
  return panel(title('Get mods','download',grow(),button('Find mods on GameBanana','compass',()=>act('open',{what:'gamebanana'}))),
    text('Find a Roblox mod on GameBanana, copy its link and paste it here. Nova downloads it, unpacks it and puts the files in the right place. Do you already have a mod, a sky or a font as a .zip? Press Open a file.'),
    el('div',{className:'row nowrap'},link,install,button('Open a file','zip',()=>act('modFile',{kind:'mod'}))),
    live(s=>[s.shop,s.packs.length],([shop])=>[shop.message&&el('p',{className:shop.busy?'busy':'good'},shop.message),shop.choices.length>0&&el('div',{className:'tiles small-tiles scroll'},shop.choices.map((c,index)=>tile(false,()=>act('modPick',{index}),'wide',svg('download'),el('div',{className:'grow'},el('strong',{className:'clip'},c.name),el('small',{className:'clip'},c.detail)))))]),
    live(s=>s.packs.some(p=>p.on)||s.mods.font==='My file',on=>on&&nextStep()),el('h3',{},'Good ones to start with'),
    live(s=>s.shop.busy,busy=>el('div',{className:'tiles small-tiles'},tips.map(([id,name,author,icon])=>{const t=tile(false,()=>get('gamebanana.com/mods/'+id),'wide',svg(icon),el('div',{className:'grow'},el('strong',{className:'clip'},name),el('small',{className:'clip'},'by '+author)));t.disabled=busy;t.removeAttribute('aria-pressed');return t;}))),
    small("These mods are made by other people, not by Nova. Nova only downloads files that GameBanana's virus scan marked as clean, only keeps pictures and sounds, and never runs anything from them."));
}
// The fonts from DaFont that aren't here yet.
const fontTips=()=>live(s=>[s.fonts,s.shop,s.mods.font],([here,shop,font])=>{const left=state.options.fontTips.filter(t=>!here.includes(t.name));if(!left.length)return [];
  return [el('h3',{},'Popular fonts from DaFont'),el('div',{className:'tiles small-tiles'},left.map(t=>{const b=tile(false,()=>act('fontGet',{id:t.id}),'wide',svg('download'),el('div',{className:'grow'},el('strong',{className:'clip'},t.name),el('small',{className:'clip'},t.detail),el('small',{className:'clip'},'by '+t.author)));b.disabled=shop.busy;b.removeAttribute('aria-pressed');return b;})),shop.message&&el('p',{className:shop.busy?'busy':'good'},shop.message),shop.message&&(font==='My file'||here.includes(font))&&nextStep(),
    small('Nova gets these from DaFont by itself when it opens. If one is still here, press it to try again. They are free for personal use only, so if you make money with what you do, ask the maker first.')];});
const yourMods=()=>live(s=>s.packs,packs=>packs.length&&panel(title('Your mods','layers'),
  text('Everything you downloaded is here. Turn a mod on or off, then press Build and open Roblox at the top. A sky is six pictures, one for each side, and only one sky can be on. Built-in choices take priority.'),
  packs.map(p=>[line(),el('div',{className:'row'},toggle('',p.on,on=>act('pack',{id:p.id,on})),el('div',{className:'grow'},el('strong',{},`${p.name} · ${p.kinds}`),p.credit&&el('small',{},p.credit)),
    p.page&&button('More from this mod','library',()=>act('modFind',{link:'gamebanana.com/mods/'+p.page})),symbol('trash','Delete '+p.name,async()=>{if(await sure(`Delete ${p.name}?`,"This deletes Nova's copy of the mod. You can install it again later.",'Delete'))act('pack',{id:p.id,delete:true});}))])));
function cursorPreview(){
  return live(s=>[s.mods.cursor,s.mods.tip,s.mods.arrow,s.mods.aim],([name,tip])=>name!=='Original'&&el('div',{className:'row'},el('div',{className:'aim'},el('img',{src:'cursor.png?'+Date.now(),alt:'The cursor, with a red dot where it clicks'}),el('i')),
    stack(el('strong',{},name==='My file'?'Your PNG':name),row(choice('It clicks with',[{name:'Automatic',value:null},{name:'The tip',value:true},{name:'The middle',value:false}],tip,v=>act('mods',{tip:v}))),small("The red dot is the spot that clicks. It isn't in the real cursor."))));
}
const wanted=()=>live(s=>s.mods,m=>{const any=m.sky!=='Original'||m.cursor!=='Original'||m.font!=='Original'||m.sound!=='Original'||m.fps||m.plain||m.emoji!=='Original'||Object.keys(m.sounds).length||m.shiftLock||m.packs.length||m.quality>=0||m.smooth||m.loading.style!=='Original';
  return !any&&[row(button('Enable colored cursor','cursor',()=>act('mods',{cursor:'Colored arrow'}))),text('Pick a sky, a cursor, a mod or FPS mode, or enable the colored cursor to start.')];});
// A newer Nova. Nova never installs it by itself.
const updateNote=()=>live(s=>s.update,v=>v&&panel(title(`Nova ${v} is here`,'download'),text('To update: 1. Copy the command. 2. Close Nova. 3. Open PowerShell from the Start menu, paste it and press Enter. Your games and settings are kept.'),
  row(button('Copy the command','link',()=>act('copyUpdate',{},'Copied. Now close Nova and paste it in PowerShell.'),true),button("See what's new",'out',()=>act('open',{what:'release'})))));
// The Extras page. Its music and party parts are also in the HUD.
const extras=(change,done)=>act('extras',change,done),playTime=s=>{const m=Math.floor(s/60);return m<1?'Under a minute':m<60?m+' min':`${Math.floor(m/60)} h ${m%60} min`;};
const music=()=>[live(s=>[s.extras.songs,s.live.extras],([songs,now])=>[songs>0&&[el('strong',{className:'clip'},now?.song||`${songs} songs ready`),row(button('Back','reset',()=>act('musicSkip',{by:-1})),button(now?.playing?'Pause':'Play',now?.playing?'stop':'play',()=>act('musicToggle'),true),button('Skip','play',()=>act('musicSkip',{by:1})))],
    row(button('Add songs','plus',()=>act('musicAdd')),button('Add a folder','folder',()=>act('musicFolder')),songs>0&&button('Clear list','x',()=>act('musicClear'))),now?.music&&text(now.music,'accent')]),
  live(s=>s.extras.songs>0&&s.extras.volume,v=>v!==false&&slider('Volume',0,1,.05,v,n=>Math.round(n*100)+'%',volume=>extras({volume})))];
const party=()=>{ask('partyRooms').catch(()=>{});return live(s=>[s.extras.rooms,s.extras.partyRoom,s.extras.party,s.extras.partyBusy],([rooms,room,said,busy])=>[rooms.length?[select('Chat',[{value:'',name:'Pick a chat'},...rooms],room,partyRoom=>extras({partyRoom})),row(button('Call my party','people',()=>act('partyCall'),true,{disabled:!room||busy}))]:text('Start a private chat or a group in Social first.'),said&&text(said,'accent')]);};
const shots=()=>[row(button('Screenshot','photo',()=>act('screenshot'),!isHud),button('Open folder','folder',()=>act('shotFolder'))),live(s=>s.live.extras?.shot,t=>t&&text(t,'accent'))];
function setupCode(){
  const code=el('input',{type:'text',placeholder:"Paste a friend's code",'aria-label':"A friend's setup code",maxLength:4000});
  const use=async()=>{let what;try{what=await ask('setupRead',{text:code.value});}catch(e){notice(e.message);return;}if(await sure('Use this setup?',what+'. This replaces your picks for these.','Use it')){await act('setupUse',{text:code.value},'Setup loaded. Build your copy to see the sky, cursor and textures.');code.value='';}};
  return [row(button('Copy my code','copy',()=>act('setupCopy',{},'Your setup code is copied.'),true)),el('div',{className:'row nowrap'},code,button('Use it','check',use)),small('The code has your shader, crosshairs, sky, cursor, emoji color, textures, FPS mode and season. It also works on a Mac. Your own files, name and chats are never in it.')];
}
// Snow, pumpkins, hearts or blossom over Nova's window.
const pieces={Snow:['❄️','•','•'],Halloween:['🎃','👻','🦇'],Hearts:['💜','🩷','❤️'],Blossom:['🌸']};
function falling(kind){
  const old=$('falling');if(old?.dataset.kind===kind)return;old?.remove();if(!kind||matchMedia('(prefers-reduced-motion:reduce)').matches)return;
  const c=el('canvas',{id:'falling'}),g=c.getContext('2d'),part=k=>{const v=Math.sin(k)*43758.5;return v-Math.floor(v);};c.dataset.kind=kind;c.setAttribute('aria-hidden','true');document.body.append(c);
  const draw=ms=>{
    if(!c.isConnected)return;requestAnimationFrame(draw);const scale=devicePixelRatio,w=innerWidth,h=innerHeight,now=ms/1000;if(c.width!==Math.round(w*scale)||c.height!==Math.round(h*scale)){c.width=Math.round(w*scale);c.height=Math.round(h*scale);}
    g.setTransform(scale,0,0,scale,0,0);g.clearRect(0,0,w,h);g.fillStyle='#fff';
    for(let i=1;i<=34;i++){const p=k=>part(i*k+k),high=h+60;g.globalAlpha=.2+p(5.1)*.35;g.font=`${9+p(9.2)*11}px "Segoe UI Emoji",sans-serif`;g.fillText(pieces[kind][i%pieces[kind].length],p(3.3)*w+Math.sin(now*.6+i)*18,(p(7.7)*high+now*(18+p(12.9)*30))%high-30);}
  };requestAnimationFrame(draw);
}
// Sounds, emojis and textures that go into the copy.
const moreMods=()=>[
  panel(title('Movement sounds','sound'),live(s=>s.mods.sounds,mine=>Object.entries(state.options.moves).map(([spot,name])=>row(select(name,[{value:'Original',name:"Roblox's own"},...state.options.mods.sound,{value:'My file',name:'Your own file…'}],mine[spot]||'Original',v=>v==='My file'?act('modFile',{kind:'move',spot}):act('moveSound',{spot,name:v},`${name}: ${v==='Original'?"Roblox's own sound":v}. Build the copy to hear it.`)),
    mine[spot]&&symbol('play','Listen to '+name,()=>new Audio(mine[spot]==='My file'?`own/move-${spot}?${Date.now()}`:`sounds/${encodeURIComponent(mine[spot])}.ogg`).play().catch(()=>notice('This sound could not be played.')),'round'),mine[spot]==='My file'&&button('Change','',()=>act('modFile',{kind:'move',spot}))))),
    small('MP3 or OGG, up to 2 MB. Only you hear them, and games with their own sounds keep those.')),
  panel(title('Emojis and textures','bulb'),live(s=>s.mods.emoji,e=>select('Emoji color',[{value:'Original',name:"Roblox's own"},...state.options.emojis],e,emoji=>act('mods',{emoji}))),small('Changes the colors of emojis in Roblox, like in the chat. Only you see it.'),line(),
    live(s=>s.mods.plain,on=>toggle('Plain textures',on,plain=>act('mods',{plain}))),small("Makes plastic, studs and water smooth. Grass, brick and wood come from Roblox's servers, so those stay. FPS mode already does this."))];
const visited=new Set();

const pages={
  home:{name:'Home',sub:'Your games and Nova friends',draw(){return [updateNote(),
    el('div',{className:'row between'},el('div',{},eyebrow('Nova home'),el('h1',{},'Play and connect')),button('Background','themes',()=>go('appearance'))),playingNow(),
    live(s=>s.live.roblox,ok=>!ok&&panel('',row(el('span',{className:'grow'},"Roblox isn't installed on this PC yet."),button('Get Roblox','out',()=>act('open',{what:'roblox'}),true)))),
    el('div',{className:'row between'},title('Nova friends','people'),button('Social','chat',()=>go('chat'))),text('Chat with everyone who uses Nova, privately or in a group.'),row(button('Start chatting','add',()=>go('chat'))),line(),
    el('div',{className:'row between'},el('h2',{className:'large'},'Your games'),button('Add game','plus',()=>editGame())),
    collection(g=>el('article',{className:'card'},art(g),el('h3',{className:'clip',title:g.name},g.name),el('div',{className:'row between'},button('Play','play',()=>play(g),true),favorite(g))))];}},
  chat:{name:'Social',sub:'Connect with linked Nova accounts',draw(){const frame=el('iframe',{src:state.live.chat,title:'Nova Chat',allow:'microphone; clipboard-write'});return [el('div',{className:'row between'},el('h2',{},'Nova Chat'),button('Reload','reload',()=>{frame.src=state.live.chat;})),frame];}},
  library:{name:'Library',sub:'Your personal collection',draw(){return [
    el('section',{className:'panel hero'},el('div',{className:'stack'},eyebrow('Launch deck'),el('h1',{},'Your launchpad.'),text('Your Roblox collection, ready when you are.'),row(button('Add a game','plus',()=>editGame(),true),button('Themes','themes',()=>go('themes')))),orbit(()=>[state.theme.accent,state.theme.second])),
    el('div',{className:'row between'},el('div',{className:'row'},el('h2',{className:'large'},'Game collection'),live(s=>s.games.length,n=>el('span',{className:'count'},String(n)))),symbol('plus','Add a game',()=>editGame(),'round')),
    collection(g=>state.layout.list?el('article',{className:'card list'},art(g),el('div',{className:'grow'},el('h3',{className:'clip'},g.name),el('small',{className:'mono'},'PLACE  '+g.place),state.playTime[g.place]>0&&el('small',{className:'accent'},'Played '+playTime(state.playTime[g.place]))),favorite(g),button('Play','play',()=>play(g),true),more(g))
      :el('article',{className:'card'},art(g,favorite(g)),el('h3',{className:'clip',title:g.name},g.name),el('small',{className:'mono'},(g.link?'PRIVATE  ':'PLACE  ')+g.place),state.playTime[g.place]>0&&el('small',{className:'accent'},'Played '+playTime(state.playTime[g.place])),el('div',{className:'row between'},button('Play','play',()=>play(g),true),more(g))),'dark',()=>state.layout.list?'stack':'cards tall')];}},
  circle:{name:'AFK Circle',sub:'Circle walking for the focused Roblox window',draw(){return [panel(title('Circle walk','circle'),text('Walk a repeating loop using the standard WASD controls while the Roblox game is focused.'),
      live(s=>s.circle,c=>[choice('Walking speed',state.options.speeds,c.speed,speed=>act('circle',{speed})),select('Stop after',state.options.times.map(m=>({name:m?m+' min':'Until turned off',value:m})),c.minutes,m=>act('circle',{minutes:+m}))]),walk(),small(helpWalk+' Your PC stays awake while it runs.')),
    panel(title('Before you start','info'),small("Close chat and menus, and keep the camera steady. The path depends on the game's controls and obstacles. Roblox can still disconnect idle players. Check the experience rules before using automation, as it may put your account at risk."))];}},
  daily:{name:'Daily Games',sub:'Three offline challenges that refresh each day',draw(){return [panel(title('Daily arcade','daily'),live(s=>[s.daily.completed.length,s.daily.streak],([done,streak])=>text(`${done}/3 completed · ${streak} day streak`,'accent')),small('Play three challenges each day. They refresh at local midnight and work offline.')),
    live(s=>s.daily.puzzles,puzzles=>puzzles.map((p,index)=>{
      const guess=el('input',{type:'text',placeholder:'Your answer','aria-label':'Answer for '+p.title}),hint=text('','accent'),said=text(''),check=async()=>{if(guess.value.trim()&&await act('daily',{index,guess:guess.value})===false)said.textContent='Not quite. Try again.';};guess.onkeydown=e=>{if(e.key==='Enter')check();};
      return live(s=>s.daily.completed.includes(index),done=>panel(title(p.title,done?'check':'pad'),el('p',{className:'prompt'},p.prompt),done?text('Completed','accent'):[guess,row(button('Check','check',check,true),button('Hint','bulb',()=>{hint.textContent=hint.textContent?'':p.hint;})),hint,said]));}))];}},
  servers:{name:'Servers',sub:'Browse public servers and rejoin a saved instance',draw(){return [
    panel(title('Quick join','clock'),live(s=>[byPlayed(s.games)[0],s.lastServer],([g,last])=>[g?el('div',{className:'row between'},el('span',{},'Last played · '+g.name),button('Join game','play',()=>play(g))):text('Play a game to enable quick join.'),
      last&&[el('div',{className:'row between'},el('span',{},'Last selected server · '+last.name),button('Rejoin server','reload',()=>join(last))),small('A server may close or fill before you rejoin.')]])),
    live(s=>[s.saved,s.history],([saved,history])=>(saved.length||history.length)&&panel(title('Saved servers','star'),saved.length?saved.map(s=>server(s,s.name,s.server.slice(0,8))):small('Star a search result to save it.'),history.length&&[line(),title('Recently joined','clock'),history.map(s=>server(s,s.name,s.server.slice(0,8)))])),
    panel(title('Find a server','servers'),finder(),small('Public lists come from Roblox. Region results are approximate and depend on the lookup service.'))];}},
  mods:{name:'Roblox Mods',sub:'Customize your Roblox client assets',draw(){return [
    studio(),opening(),fakeVerify(),
    getMods(),yourMods(),
    panel(live(s=>s.mods.fps,on=>toggle('FPS mode',on,fps=>{act('mods',{fps});if(fps)act('shader',{look:'Off'});},'gauge')),text('Makes Roblox simpler so it can run faster: flat plastic, studs and water, blurry textures, no grass, less detail far away and the lowest graphics level. Then build the copy.'),small("Turning it on turns off game shaders, because they cost frames. Pictures that a game's maker added stay, just blurrier. Roblox decides which of these settings it follows, and it can change that in an update.")),
    panel(title('Roblox background','photo'),text("Changes the color behind your games and friends in the Roblox app. You don't need to build a copy."),backdrop('home',s=>s.home,'Original')),
    gallery(),...moreMods(),
    el('div',{className:'halves'},
      panel(title('Roblox font','font'),live(s=>[s.mods.font,s.ownFont],([name])=>[toggle('Replace UI fonts',name!=='Original',on=>act('mods',{font:on?state.options.mods.font[0]:'Original'})),name==='Original'?text('No font selected'):(()=>{const p=el('p',{className:'letters'},'Aa 123');p.style.fontFamily=font(name);return [p,text(fontName(name))];})()]),row(button('Choose TTF, OTF or ZIP','folder',()=>act('modFile',{kind:'font'})))),
      panel(title('Roblox sound','sound'),live(s=>[s.mods.sound,s.mods.target],([name,target])=>[toggle('Replace client sound',name!=='Original',on=>act('mods',{sound:on?state.options.mods.sound[1]:'Original'})),select('Sound',[{value:'ouch.ogg',name:'Damage · ouch'},{value:'oof.ogg',name:'Legacy death · oof'}],target,v=>act('mods',{target:v})),text(name==='Original'?'No sound selected':name==='My file'?'Your sound':name)]),small('Try Brick Clatter in Fonts and sounds. Games may use their own sounds.'),row(button('Choose OGG','folder',()=>act('modFile',{kind:'sound'})))),
      panel(title('Graphics','settings'),live(s=>[s.mods.quality,s.mods.smooth],([q,m])=>[select('Texture quality',[{value:-1,name:'Default'},...[0,1,2,3].map(v=>({value:v,name:'Level '+v}))],q,v=>act('mods',{quality:+v})),select('Smooth edges',[{value:0,name:'Default'},...[2,4,8].map(v=>({value:v,name:v+'x'}))],m,v=>act('mods',{smooth:+v}))]),small('Only for the copy. Roblox may ignore a setting it no longer supports.')),
      panel(title('Managed copies','folder'),text("Your original Roblox installation is left alone. Building a new copy deletes the older ones. A copy that's open goes the next time you build."),live(s=>s.live.mods?.built&&!s.live.mods.busy,built=>row(button('Open copies folder','folder',()=>act('modFolder')),built&&button('Delete the copy','trash',async()=>{if(await sure('Delete your modded copy?','Nova then opens your normal Roblox. Your picks stay.','Delete'))act('modRemove');})))) ),
    small('Roblox updates can change asset paths. Nova checks the signature of your Roblox before copying it and does not patch Roblox game code. Some Roblox UI elements use game-provided fonts and cursors.')];}},
  skies:{name:'Skies',sub:'Change the sky in Roblox',draw(){return [
    studio(),
    panel(title('Sky changer','skies',underWorks()),text('Pick a sky, then press Build and open Roblox at the top.'),skyTiles(),small("It shows in games that use Roblox's built-in sky. Many games, like RIVALS, download a sky of their own. Nova can't change those on Windows yet."))];}},
  cursors:{name:'Cursors',sub:"Roblox's cursor and your crosshair",draw(){return [
    panel(live(s=>s.crosshair.enabled,on=>toggle('Crosshair',on,enabled=>act('crosshair',{enabled}),'scope')),text("Shows a crosshair in the middle of your game. It works right away in every game, and you don't need to build a copy."),crossTiles(),
      live(s=>s.crosshair.color,c=>color('Color',c,v=>act('crosshair',{color:v}))),live(s=>s.crosshair.size,v=>slider('Size',6,60,1,v,String,size=>act('crosshair',{size}))),live(s=>s.crosshair.thickness,v=>slider('Thickness',1,8,1,v,String,thickness=>act('crosshair',{thickness}))),live(s=>s.crosshair.nudge,v=>slider('Move up or down',-40,40,1,v,String,nudge=>act('crosshair',{nudge}))),
      live(s=>s.crosshair.outline,on=>toggle('Black outline',on,outline=>act('crosshair',{outline}))),live(s=>!!s.mods.shiftLock,on=>row(button('Use as cursor too','cursor',()=>act('mods',{cursor:'My crosshair'},'Your crosshair is the cursor. Build the copy to use it.')),button('Use for Shift Lock too','lock',()=>act('mods',{shiftLock:true},'Build the copy to use it for Shift Lock.')),on&&button('Undo','',()=>act('mods',{shiftLock:false})))),
      small("The cursor and Shift Lock need a built copy. If the crosshair isn't exactly in the middle, use Move up or down. It only shows where the middle is. It doesn't aim for you.")),
    studio(),
    panel(live(s=>s.mods.cursor!=='Original',on=>toggle('Roblox cursor',on,v=>act('mods',{cursor:v?'Colored arrow':'Original'}),'cursor')),text('Pick a cursor, then press Build and open Roblox above.'),cursorTiles(),
      live(s=>s.mods.arrow,c=>row(el('span',{className:'label'},'Arrow color'),el('input',{type:'color',value:c.toLowerCase(),'aria-label':'Arrow color',onchange(){act('mods',{arrow:this.value});}}),button('Choose PNG','photo',()=>act('modFile',{kind:'cursor'})))),cursorPreview())];}},
  extras:{name:'Extras',sub:'Stats, screenshots, music, parties and more',draw(){return [playingNow(),
    panel(title('On your screen','gauge'),live(s=>s.extras,x=>[toggle('Clock and time in this game',x.stats,stats=>extras({stats})),toggle('FPS',x.fps,fps=>extras({fps})),toggle('Clicks each second',x.clicks,clicks=>extras({clicks})),toggle('Keys and mouse buttons',x.keys,keys=>extras({keys})),select('Corner',corners,x.corner,corner=>extras({corner}))]),
      small("Shows over Roblox, and clicks go through it. FPS counts new pictures in the Roblox window, so it can't go above what your screen shows. Windows can draw a thin yellow line around Roblox while FPS or zoom is on. The keys are W, A, S, D, Shift and Space, and nothing you press is saved.")),
    panel(title('Screenshots and clips','photo'),shots(),small("Saves a picture of the Roblox window without Nova's HUD in Pictures, Nova. For a clip, press Win + Alt + G in the game: Windows' own Game Bar saves the last 30 seconds. Turn that on once in Windows' Settings, under Gaming, Captures.")),
    panel(title('A look for each game','sparkles'),live(s=>s.playing,g=>g?row(button('Save this look for '+g.name,'plus',()=>act('saveLook',{},'Saved. It comes on when you join '+g.name+'.'),true)):small('Join a game, set up your shader and crosshair, then come back here and save them for that game.')),
      live(s=>s.extras.looks,looks=>{const all=Object.entries(looks).sort((a,b)=>a[1].name.localeCompare(b[1].name));return [all.map(([root,l])=>el('div',{className:'item'},el('div',{className:'grow'},el('div',{className:'clip'},l.name),el('small',{},`Shader: ${l.shader.look} · Crosshair: ${l.crosshair.enabled?'on':'off'}`)),symbol('trash','Remove the look for '+l.name,()=>act('removeLook',{root})))),all.length>0&&small('Your normal look comes back when you leave the game.')];})),
    panel(title('Where your server is','servers'),live(s=>[s.extras.place,s.extras.where],([on,where])=>[toggle("Show the city of the server I'm in",on,place=>extras({place})),on&&where&&text(where,'accent')]),small('Nova asks ipinfo.io where the game server\'s address is. Like every website, it also sees your own address. It can be wrong about the city.')),
    panel(title('Party','people'),party(),live(s=>[s.extras.partyTell,s.extras.partyRoom],([on,room])=>{const t=toggle('Tell this chat when I join a game',on,partyTell=>extras({partyTell}));t.lastChild.disabled=!room;return t;}),small('Everyone in the chat who has Nova open gets a notification, and a click on it joins you. A message with your game goes into the chat.')),
    panel(title('Music','sound'),music(),small('Plays songs from your PC. In a game, Ctrl + Alt + P plays or pauses and Ctrl + Alt + N skips.')),
    panel(title('Zoom','search'),live(s=>[s.extras.zoom,s.live.extras?.zoom],([z,said])=>[select('Zoom',[{value:0,name:'Off'},...state.options.zooms.map(v=>({value:v,name:v+'×'}))],z||0,v=>extras({zoom:+v})),said&&text(said,'accent')]),small("Press Ctrl + Alt + Z in a game to zoom in and again to go back. It doesn't work in shooters, where it would be unfair. Clicks still go where they would without zoom.")),
    panel(title('Discord status','chat'),live(s=>s.extras.discord,on=>toggle('Show my game on Discord',on,discord=>extras({discord}))),el('input',{type:'text',inputMode:'numeric',maxLength:24,placeholder:'Discord application ID','aria-label':'Discord application ID',value:state.extras.discordApp,onchange(){extras({discordApp:this.value});}}),live(s=>s.live.extras?.discord,t=>t&&text(t,'accent')),
      small("This needs a free Discord application once. Open discord.com/developers, press New Application, call it Roblox or Nova, and paste its Application ID here. The ID isn't a secret. Never paste a token.")),
    panel(title('Seasons','cloud'),live(s=>s.extras.season,now=>select('Falling things',[{value:'',name:'Off'},...state.options.seasons],now||'',season=>extras({season}))),small("Falls over Nova's window, not over Roblox. By date shows snow in December, pumpkins in October, hearts in February and blossom in April.")),
    panel(title('Share your setup','link'),setupCode())];}},
  shaders:{name:'Shaders',sub:'Change how your games look',draw(){return [
    panel(title('Game shaders','shaders'),text("Pick a look for Roblox. It works in every game, and you don't need to build a copy."),lookTiles(),live(s=>[s.shader.look,s.shader.strength],([look,v])=>look!=='Off'&&slider('Strength',.2,1,.05,v,n=>Math.round(n*100)+'%',strength=>act('shader',{strength}))),live(s=>s.live.shader,m=>m&&text(m,'accent')),
      small("Nova records only the Roblox window and draws the look on top, so Roblox itself isn't changed. Nothing is saved or sent. Shaders stay off on the Roblox home page. In a game, a look starts once you move or look around, because Nova finds menus by watching what stays still. A big menu can still look a little different while it's open. Shaders use more power and add a tiny delay."))];}},
  hud:{name:'Game HUD',sub:'Customize the panel shown over Roblox',draw(){
    const scene=el('div',{className:'scene'},[...Array(12)].map((_,i)=>{const b=el('i');b.style.height=24+i*19%45+28+'px';return b;}),live(s=>s.hud,h=>{const x=h.x??(h.corner.endsWith('Right')?1:0),y=h.y??(h.corner.startsWith('top')?0:1),mini=el('div',{className:'mini'},el('b',{},'✦ Nova HUD'),el('span',{},'Quick'),el('span',{},'Servers'),el('u'),el('u'));mini.style.left=`calc(12px + ${x} * (100% - 134px))`;mini.style.top=`calc(12px + ${y} * (100% - 102px))`;mini.hidden=!h.enabled;return mini;}));
    return [panel(title('Game window overlay','appearance'),text('Nova keeps watching for Roblox while Nova is open. The panel returns when you rejoin or reopen Roblox, even if you launch it outside Nova.'),live(s=>s.hud.enabled,on=>toggle('Show HUD whenever Roblox is open',on,enabled=>act('hud',{enabled}))),live(s=>s.live.hud,said=>said&&text(said,'accent')),scene,small("Nova has to stay open, and it can be minimized. If Roblox is in fullscreen and you can't see the HUD, press Alt + Enter or F11 in Roblox. Are you streaming with OBS? Game Capture only films the game itself, so pick Display Capture to show the HUD to your viewers.")),
      panel(title('HUD layout','settings'),position(),text('You can also drag the HUD by its top bar. Pick a corner to put it back.')),
      panel(title('Chat button','chat'),text('A round button next to the HUD. Press it to chat in the game, and drag it wherever you want.'),live(s=>s.chat,c=>[toggle('Show the chat button',c.enabled,enabled=>act('chat',{enabled})),c.x!=null&&row(button('Put it back next to the HUD','reset',()=>act('chat',{reset:true})))])),panel('',notes())];}},
  appearance:{name:'Appearance',sub:'Arrange your workspace and preview backgrounds',draw(){return [
    panel(title('Live workspace preview','eye'),live(s=>[s.layout,s.window,s.theme],([l])=>el('div',{className:'mock '+{Sidebar:'side','Top navigation':'top','Icon rail':'rail'}[l.nav]+(l.list?' rows':'')},el('div',{},el('i'),[...Array(5)].map(()=>el('u'))),el('div',{},el('b'),el('div',{},[1,2,3].map(()=>el('p',{},el('i'),el('u'),el('u'))))))),text('Your changes show right away.','small')),
    panel(title('Layout','appearance'),live(s=>s.layout,l=>[choice('Navigation',state.options.navs,l.nav,nav=>act('layout',{nav})),choice('Game collection',[{name:'Cards',value:false},{name:'List',value:true}],l.list,list=>act('layout',{list})),toggle('Compact cards and rows',l.compact,compactCards=>act('layout',{compactCards}))])),
    panel(title('Window background','photo'),backdrop('window',s=>s.window,'Theme'))];}},
  themes:{name:'Theme Studio',sub:'Shape the look of your workspace',draw(){
    const swatch=(a,b,c)=>{const s=el('div',{className:'swatch'},mark());s.style.background=`linear-gradient(100deg,${a},${b},${c})`;return s;},find=search('Search fonts',{oninput(){draw();}}),grid=el('div',{className:'tiles fonts'});
    const draw=()=>{const names=allFonts().filter(n=>fontName(n).toLowerCase().includes(find.lastChild.value.trim().toLowerCase()));grid.replaceChildren(...(names.length?names.map(name=>{const top=el('div',{className:'sample'},'Nova 0123');top.style.fontFamily=font(name);return el('article',{className:'tile'+(state.theme.font===name?' on':'')},top,el('strong',{},fontName(name)),row(button('Nova','',()=>act('theme',{font:name},fontName(name)+' applied to Nova.')),button('Roblox','',()=>act('mods',{font:name},fontName(name)+' selected. Build the copy to use it.').then(()=>go('mods')))));}):[text('No matching fonts.')]));};
    return [eyebrow('Preset gallery'),live(s=>s.theme.name,now=>el('div',{className:'tiles themes'},state.options.themes.map(t=>tile(t.name===now,()=>act('theme',{name:t.name}),'',swatch(t.accent,t.second,t.background),el('strong',{},t.name))))),
      row(button('Reset theme','reset',async()=>{if(await sure('Reset the theme?','Your game library stays intact.','Reset theme')){act('theme',{name:'Nova Violet'});act('theme',{font:''});}})),
      panel(title('Shader presets','sparkles'),text("Apply one of these color palettes to Nova. The moving backgrounds are only in the Mac version."),live(s=>[s.theme.accent,s.theme.background],([a,b])=>el('div',{className:'tiles palettes'},palettes.map(([name,accent,second,background])=>el('article',{className:'tile'+(a===accent&&b===background?' on':'')},(()=>{const p=el('div',{className:'preview'});p.style.background=`radial-gradient(90% 120% at 90% 0,${accent}99,transparent),radial-gradient(80% 110% at 0 110%,${second}80,transparent),${background}`;return p;})(),el('strong',{},name),row(button('Apply','check',()=>act('theme',{accent,second,background})))))))),
      panel(title('Color system','themes'),live(s=>s.theme,t=>[['accent','Accent'],['second','Secondary'],['background','Background'],['surface','Surface']].map(([key,label])=>color(label,t[key],v=>act('theme',{[key]:v}))))),
      panel(title('Font gallery','font'),live(s=>[s.ownFont,s.fonts],()=>text(allFonts().length+' fonts. Use one in Nova, or pick it for Roblox and build the copy.')),row(find,button('Add your own','folder',()=>act('modFile',{kind:'font'})),live(s=>s.theme.font,f=>f&&button("Use the PC's own font",'reset',()=>act('theme',{font:''})))),fontTips(),live(s=>[s.theme.font,s.ownFont,s.fonts],()=>{draw();return grid;}),small("Nova's fonts cover basic Latin letters. 37 of them are free fonts by other people, and their licenses come with Nova. "+state.options.fontTips.map(t=>t.name).join(', ')+" come from DaFont and are for personal use only. A font you add stays on this PC."))];}},
  guide:{name:'Guide',sub:'Get started and find customization resources',draw(){
    const steps=[['Add a game','Open Library, press +, then paste a Roblox game link or place ID. Star your favorites and press Play to launch.','library'],['Arrange your window','In Appearance, switch between sidebar and top navigation, choose cards or a list, and pick a color or picture behind it.','appearance'],['Choose Roblox assets','In Roblox Mods, pick a font and a sound, or use your own TTF/OTF font and OGG sound. Skies, Cursors and Shaders have their own tabs. Brick Clatter targets the legacy death sound. Some games use their own assets.','mods'],
      ['Build and launch','Use Build modded copy and review the confirmation. Close Roblox before launching the copy. Your original installation stays where it is.','mods'],['Find a server','In Servers, enter a place ID and browse public servers. Rejoin your last selected instance if it is still open. Region lookup is optional and uses a third-party service.','servers'],['Style Nova','Theme Studio controls the colors and font in Nova. To change how Roblox looks, open Shaders.','themes']];
    const box=stack(),draw=()=>{const bar=el('div',{className:'progress'},el('i'));bar.firstChild.style.width=visited.size/steps.length*100+'%';box.replaceChildren(small(`${visited.size} of ${steps.length} steps checked · progress lasts for this visit`),bar,...steps.flatMap(([name,words,page],i)=>[el('div',{className:'step'},plain('✓',()=>{visited.has(i)?visited.delete(i):visited.add(i);draw();},'tick',{'aria-pressed':String(visited.has(i)),'aria-label':'Mark step complete'}),stack(el('strong',{},`${i+1}. ${name}`),text(words),row(button('Open '+pages[page].name,page,()=>go(page))))),line()]));};draw();
    const links=[['Google Fonts','Fonts · check the font’s license','fonts'],['OpenGameArt','Search for cursor PNGs and textures · licenses vary','art'],['Kenney Assets','Game UI and graphics · check each pack’s terms','kenney'],['Freesound','Sound effects · check attribution and license','freesound'],['Roblox deep links','Official information about game links','links']];
    return [panel('',eyebrow('Getting started'),el('h1',{},'Nova walkthrough'),box),panel(title('Find more assets','link'),text('Check each creator’s license before using a file. Nova accepts PNG cursors, TTF/OTF fonts and OGG sounds.'),links.map(([name,words,what])=>[el('div',{className:'row between'},el('div',{},el('strong',{},name),small(words)),button('Visit','out',()=>act('open',{what}))),line()]))];}},
  settings:{name:'Settings',sub:'Preferences and app information',draw(){return [updateNote(),
    panel(title('Experience','settings'),live(s=>s.layout.pictures,on=>toggle('Show Roblox game thumbnails',on,pictures=>act('layout',{pictures}))),text('Thumbnails are fetched from Roblox when visible. Turn this off to use generated artwork.','small'),
      live(s=>s.chatNotices,on=>toggle('Chat notifications',on,on=>act('chatNotices',{on}))),text("Shows a notification for new messages in Nova Chat while Nova is open. The red number on Nova's icon is always there. If you see no notifications, turn them on for Nova in Windows' Settings, under Notifications.",'small'),
      live(s=>s.shareGame,on=>toggle('Let people in Nova Chat join me',on,on=>act('share',{on}))),text("Everyone in Nova Chat sees which game you're in and gets a Join button next to your name when you're in a public server. Private servers are never shown. This only works while you're signed in to Nova Chat.",'small'),
      live(s=>s.updateChecks,on=>toggle('Tell me when there is a new Nova',on,on=>act('updateChecks',{on}))),text('Nova asks GitHub when it opens and every six hours. It never installs anything by itself.','small')),
    panel(title('About Nova','info'),text(`Nova Launcher ${state.live.version} · Independent Windows launcher`),text('Nova opens games using Roblox links and the official Roblox client. Your library and themes are stored locally. Roblox does not make, approve or support Nova.','small'),
      row(button('Discord server','chat',()=>act('open',{what:'discord'})),button('Code on GitHub','out',()=>act('open',{what:'github'})),button('Reset preferences','reset',async()=>{if(await sure('Reset preferences?','This resets the theme, layout and window background. Your game library stays intact.','Reset'))act('resetLook',{},'Preferences reset.');})))];}},

  // The HUD's own tabs.
  quick:{draw(){let list='Favorites';const find=el('input',{type:'text',placeholder:'Search games','aria-label':'Search games',oninput(){draw();}}),picker=el('div'),box=stack();
    const draw=()=>{picker.replaceChildren(choice('Games',['Favorites','Recent'],list,l=>{list=l;draw();}));const games=filters[list](state.games).filter(g=>g.name.toLowerCase().includes(find.value.trim().toLowerCase()));box.replaceChildren(...(games.length?games.map(g=>el('div',{className:'row'},el('span',{className:'grow clip'},g.name),favorite(g),button('Play','play',()=>play(g)))):[text(list==='Recent'?'Games you play show up here.':'Star a game in Nova to see it here.')]));};
    return [updateNote(),el('h2',{},'Quick join'),playingNow(),picker,find,live(s=>s.games,()=>{draw();return box;}),live(s=>s.lastServer,last=>last&&row(button('Rejoin last server','reload',()=>join(last))))];}},
  hudServers:{draw(){let list='Saved';const picker=el('div'),box=stack(),draw=()=>{picker.replaceChildren(choice('Server list',['Saved','Recent'],list,l=>{list=l;draw();}));const all=list==='Saved'?state.saved:state.history;box.replaceChildren(...(all.length?all.map(s=>server(s,s.name,s.server.slice(0,8))):[text(list==='Saved'?'Star a server to save it here.':'Servers you join show up here.')]));};
    return [picker,live(s=>[s.saved,s.history],()=>{draw();return box;}),line(),finder()];}},
  hudCircle:{draw(){return [walk(),row(button('AFK settings','settings',()=>act('show',{page:'circle'})))];}},
  hudShaders:{draw(){return [title('Shaders','shaders'),lookTiles(),live(s=>[s.shader.look,s.shader.strength],([look,v])=>look!=='Off'&&slider('Strength',.2,1,.05,v,n=>Math.round(n*100)+'%',strength=>act('shader',{strength}))),live(s=>s.live.shader,m=>m&&small(m))];}},
  hudSkies:{draw(){return [title('Skies','skies',underWorks()),skyTiles(),small("A sky needs your Roblox copy. It shows in games that use Roblox's built-in sky."),nextStep()];}},
  hudCursors:{draw(){return [live(s=>s.crosshair.enabled,on=>toggle('Crosshair',on,enabled=>act('crosshair',{enabled}),'scope')),crossTiles(),line(),title('Roblox cursor','cursor'),cursorTiles(),small('A cursor needs your Roblox copy.'),nextStep()];}},
  tools:{draw:tools},
  notes:{draw:notes},
  // The chat panel on the game. The chat starts when you open it for the first time.
  panel:{draw(){const box=el('div',{className:'live'});return live(s=>s.chat.open,open=>{if(open&&!box.firstChild)box.append(el('iframe',{src:state.live.chat,title:'Nova Chat',allow:'microphone; clipboard-write'}));return box;});}}
};

function go(name){
  const page=pages[name];if(!page||!state)return;
  current=name;const box=$('page'),full=name==='chat'||name==='panel';box.className=full?'full':'';
  if(!floats)$('head').replaceChildren(el('div',{},eyebrow('Nova workspace / '+page.name),el('h1',{},page.name),text(page.sub)),el('span',{className:'local'},'LOCAL'));
  box.replaceChildren(...[page.draw()].flat(9).filter(Boolean));box.scrollTop=0;
  for(const b of document.querySelectorAll('#nav [data-page]'))if(b.dataset.page===name){b.setAttribute('aria-current','page');b.scrollIntoView({block:'nearest',inline:'nearest'});}else b.removeAttribute('aria-current');
}
// Pressing the bar opens or closes the panel, and dragging it moves the panel. Windows moves it, so here a press that went somewhere is only not a click.
// Windows puts the focus on the bar when the panel wakes up. It only stays there, with its ring, after the Tab key.
function grip(bar,flip){let from,tab;addEventListener('keydown',e=>tab=e.key==='Tab',true);bar.firstChild.addEventListener('focus',e=>{if(!tab)e.target.blur();tab=false;});bar.addEventListener('mousedown',e=>e.preventDefault());bar.addEventListener('pointerdown',e=>{if(e.button||e.target.closest('.symbol'))return;from=[e.screenX,e.screenY];ask('drag').catch(()=>{});});bar.addEventListener('click',e=>{if(e.target.closest('.symbol'))return;const moved=from&&e.detail&&Math.abs(e.screenX-from[0])+Math.abs(e.screenY-from[1])>5;from=undefined;if(!moved)flip();});}
// How many chat messages are new.
const badge=()=>el('b',{className:'badge',hidden:true}),badges=()=>{for(const b of document.querySelectorAll('.badge')){b.hidden=!state.unread;b.textContent=state.unread>99?'99+':state.unread;b.setAttribute('aria-label',state.unread+' new messages');}};
const link=(page,label,icon=page)=>{const b=plain('',()=>go(page));b.dataset.page=page;b.title=label;b.append(svg(icon),el('span',{},label));if(page==='chat')b.append(badge());return b;};
if(floats){
  document.body.classList.add('hud',mode);const flip=()=>isHud?act('hud',{open:!state.hud.open}):act('chat',{open:!state.chat.open});
  const bar=el('div',{className:'bar'},plain('',null,'name',{'aria-label':isHud?'Open or close the Nova HUD':'Open or close Nova Chat'}),isHud&&symbol('settings','Open Nova HUD settings',()=>act('show',{page:'hud'}),'opened'));
  bar.firstChild.append(svg(isHud?'sparkles':'chat'),el('span',{},isHud?'Nova HUD':'Nova Chat'),svg('up2'));if(!isHud)bar.append(badge());grip(bar,flip);$('nav').append(bar);
  if(isHud)$('nav').append(el('div',{className:'tabs'},link('quick','Quick'),link('hudServers','Servers','servers'),link('hudCircle','AFK','circle'),link('hudShaders','Shaders','shaders'),link('hudSkies','Skies','skies'),link('hudCursors','Cursors','cursors'),link('tools','Tools'),link('notes','Notes'),
    (()=>{const b=plain('',()=>act('chat',{open:true,enabled:true}));b.title='Open Nova Chat';b.append(svg('chat'),el('span',{},'Chat'));return b;})()));
}else{
  $('nav').append(el('div',{className:'brand'},el('div',{className:'logo'},mark()),el('div',{},el('b',{},'NOVA'),el('span',{},'LAUNCHER'))),eyebrow('Workspace'),el('div',{className:'links'},['home','chat','library','circle','daily','servers','mods','skies','cursors','shaders','extras','hud','appearance','themes','guide','settings'].map(p=>link(p,pages[p].name,p==='extras'?'sparkles':p))),
    el('div',{className:'where'},el('b',{},'LOCAL WORKSPACE'),el('p',{},'Preferences stay on this PC.'),el('span',{id:'version'})));
}
ask('state').then(s=>{update(s);if($('version'))$('version').textContent='NOVA  /  '+s.live.version;},e=>notice(e.message));
