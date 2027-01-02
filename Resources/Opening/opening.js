'use strict';
// The animation that plays over Roblox when it opens. The Mac and Windows apps show this same page, and fade its window out at the end.
// style: Warp, Portal, Blocks or Neon. a, b, back: colors. loop: play again and again, for the preview. at: one still picture, in seconds.
const ask=window.OPENING||Object.fromEntries(new URLSearchParams(location.search)),LENGTH=3.2;
const canvas=document.querySelector('canvas'),c=canvas.getContext('2d'),TAU=Math.PI*2;
const color=(v,or)=>/^#[0-9a-f]{6}$/i.test(v||'')?v:or,A=color(ask.a,'#9B7BFF'),B=color(ask.b,'#41DDE8'),BACK=color(ask.back,'#10121E');
const clamp=(x,a=0,b=1)=>Math.min(b,Math.max(a,x)),part=(t,from,to)=>clamp((t-from)/(to-from)),soft=x=>x*x*(3-2*x),out=x=>1-(1-x)**3;
const back=x=>1+2.7*(x-1)**3+1.7*(x-1)**2; // Goes a little too far and comes back.
let seed=7;const random=()=>(seed=(seed*16807)%2147483647)/2147483647;
const stars=Array.from({length:420},()=>({turn:random()*TAU,far:.08+random()*.92,z:random(),size:.6+random()*1.6,pick:random()}));
const tint=pick=>pick<.45?A:pick<.9?B:'#ffffff';
let w=1,h=1;
function size(){
  // A very big window doesn't need every pixel.
  const sharp=Math.min(devicePixelRatio||1,2,Math.sqrt(2.6e6/Math.max(1,innerWidth*innerHeight)));
  w=innerWidth;h=innerHeight;canvas.width=Math.max(1,w*sharp);canvas.height=Math.max(1,h*sharp);c.setTransform(canvas.width/w,0,0,canvas.height/h,0,0);
}
function glow(x,y,r,hue,alpha){const g=c.createRadialGradient(x,y,0,x,y,Math.max(1,r));g.addColorStop(0,hue);g.addColorStop(1,hue+'00');c.globalAlpha=clamp(alpha);c.fillStyle=g;c.fillRect(x-r,y-r,r*2,r*2);c.globalAlpha=1;}

const styles={
  Warp(t){
    const x=w/2,y=h/2,reach=Math.hypot(w,h)*.62,speed=.16*t+.34*t*t,long=.02+.16*soft(part(t,0,1.6));
    glow(x,y,reach*.55,A,.3+.25*part(t,0,1.2));c.lineCap='round';
    for(const s of stars){
      const now=(s.z+speed*(.5+s.far*.7))%1,near=now*now,from=reach*(.02+near),to=reach*(.02+Math.max(0,now-long)**2);
      c.globalAlpha=clamp(now*2.2);c.strokeStyle=tint(s.pick);c.lineWidth=s.size*(.4+now*2.4);
      c.beginPath();c.moveTo(x+Math.cos(s.turn)*to,y+Math.sin(s.turn)*to);c.lineTo(x+Math.cos(s.turn)*from,y+Math.sin(s.turn)*from);c.stroke();
    }
    c.globalAlpha=1;
  },
  Portal(t){
    const x=w/2,y=h/2,u=Math.min(w,h),open=back(part(t,.05,1)),r=u*.34*Math.max(0,open);
    glow(x,y,r*2.1,B,.35);glow(x,y,r*1.2,A,.75);
    for(let i=0;i<7;i++){
      const turn=t*(1.1+i*.33)*(i%2?-1:1)+i,ring=r*(.72+i*.075);if(ring<1)continue;
      c.strokeStyle=i%2?B:A;c.globalAlpha=.9-i*.1;c.lineWidth=u*(.012-i*.0012);c.beginPath();c.arc(x,y,ring,turn,turn+TAU*(.34+.07*i));c.stroke();
    }
    for(const s of stars){
      const life=(s.z+t*(.22+s.far*.2))%1,turn=s.turn+life*3.4,away=r*(2.6-1.9*life)*(.7+s.far*.5);
      c.globalAlpha=clamp(Math.sin(life*Math.PI))*open;c.fillStyle=tint(s.pick);c.beginPath();c.arc(x+Math.cos(turn)*away,y+Math.sin(turn)*away,s.size*(1+life),0,TAU);c.fill();
    }
    c.globalAlpha=1;
  },
  Blocks(t){
    const side=Math.max(24,Math.min(w,h)/9),across=Math.ceil(w/side),down=Math.ceil(h/side);
    for(let i=0;i<across;i++)for(let j=0;j<down;j++){
      const pick=Math.abs(Math.sin(i*127.1+j*311.7)*43758.5)%1,away=Math.hypot((i+.5)*side-w/2,(j+.5)*side-h/2)/Math.hypot(w,h);
      const come=back(part(t,pick*.35+(.5-away)*.8,pick*.35+(.5-away)*.8+.5)),wave=Math.max(0,1-Math.abs(away*1.9-(t-1.1)*.9)*6);
      const s=side*.94*Math.max(0,come),x=(i+.5)*side-s/2,y=(j+.5)*side-s/2-(1-part(t,0,1.1))*side*2*pick;if(s<1)continue;
      c.globalAlpha=.16+pick*.3+wave*.5;c.fillStyle=pick<.5?A:B;c.beginPath();c.roundRect(x,y,s,s,side*.12);c.fill();
      c.globalAlpha*=.5;c.fillStyle='#ffffff';c.beginPath();c.roundRect(x,y,s,s*.16,side*.08);c.fill();
    }
    c.globalAlpha=1;glow(w/2,h/2,Math.min(w,h)*.45,BACK,1);glow(w/2,h/2,Math.min(w,h)*.3,BACK,.8);
  },
  Neon(t){
    const line=h*.6,sun=Math.min(w,h)*.3,rise=out(part(t,.1,1.3)),g=c.createLinearGradient(0,line-sun*2,0,line);
    g.addColorStop(0,B);g.addColorStop(1,A);glow(w/2,line-sun*.5,sun*2.6,A,.45);
    c.save();c.beginPath();c.rect(0,0,w,line);c.clip();c.fillStyle=g;c.globalAlpha=.9;c.beginPath();c.arc(w/2,line+sun*(1-1.55*rise),sun,0,TAU);c.fill();
    c.globalAlpha=1;c.fillStyle=BACK;for(let i=0;i<6;i++)c.fillRect(w/2-sun,line-sun*(.06+i*.13),sun*2,sun*(.055-i*.006));
    c.restore();c.strokeStyle=B;c.lineWidth=1.5;c.shadowColor=B;c.shadowBlur=8;
    for(let i=0;i<14;i++){const z=((i+t*3.2)%14)/14,y=line+(h-line)*z**2.4;c.globalAlpha=clamp(z*1.5)*.8;c.beginPath();c.moveTo(0,y);c.lineTo(w,y);c.stroke();}
    c.globalAlpha=.55;c.beginPath();for(let i=-14;i<=14;i++){c.moveTo(w/2+i*w*.035,line);c.lineTo(w/2+i*w*.22,h);}c.stroke();c.shadowBlur=0;c.globalAlpha=1;
  }
};
const MARK=[[[.08,.87],[.29,.87],[.44,.3],[.25,.3]],[[.25,.3],[.46,.3],[.77,.74],[.56,.74]],[[.56,.74],[.77,.74],[.92,.14],[.71,.14]]];
function logo(t){
  const come=part(t,.85,1.45);if(!come)return;
  const u=Math.min(w,h)*.26*Math.max(0,back(come)),x=w/2-u/2,y=h/2-u*.62,fill=c.createLinearGradient(x,y,x+u,y+u);
  fill.addColorStop(0,'#ffffff');fill.addColorStop(.5,B);fill.addColorStop(1,A);
  c.save();c.globalAlpha=clamp(come*2);c.shadowColor=A;c.shadowBlur=u*.22;c.fillStyle=fill;c.beginPath();
  for(const shape of MARK){shape.forEach(([a,b],i)=>i?c.lineTo(x+a*u,y+b*u):c.moveTo(x+a*u,y+b*u));c.closePath();}
  c.fill();c.restore();
  const words=part(t,1.25,1.75),type=Math.min(w,h)*.062;if(!words)return;
  c.globalAlpha=words;c.fillStyle='#ffffff';c.textAlign='center';c.textBaseline='middle';c.font=`800 ${type}px ui-rounded,"Segoe UI",system-ui,sans-serif`;
  const gap=type*(1.05+.5*(1-out(words)));[...'NOVA'].forEach((l,i)=>c.fillText(l,w/2+(i-1.5)*gap,h/2+Math.min(w,h)*.19));c.globalAlpha=1;
}
function draw(t){
  c.globalAlpha=1;c.fillStyle=BACK;c.fillRect(0,0,w,h);(styles[ask.style]||styles.Warp)(t);logo(t);
  const flash=t>.85?(1-part(t,.85,1.35))*.55:0;if(flash){c.globalAlpha=flash;c.fillStyle='#ffffff';c.fillRect(0,0,w,h);c.globalAlpha=1;}
}
// Someone who asked their computer for less motion gets a still picture.
const still=ask.at!==undefined?Number(ask.at):matchMedia('(prefers-reduced-motion:reduce)').matches?2.2:null;
size();addEventListener('resize',()=>{size();if(still!==null)draw(still);});
if(still!==null)draw(still);
// The clock starts with the first picture that shows, and the title tells Nova so. A page that waits out of sight hasn't started.
let begun=null;
requestAnimationFrame(function next(now){
  if(begun===null){begun=now;document.title='Playing';}
  if(still!==null)return;
  const t=(now-begun)/1000;draw(ask.loop?t%(LENGTH+.5):t);requestAnimationFrame(next);
});
