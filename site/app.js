// SPDX-License-Identifier: MIT
import {createEngine,loadSources} from './engine/src/cob3d.js'
import {createCast} from './engine/src/fx.js'
import {run} from './engine/src/tables.js'
import {ball,ring,ship} from './shapes.js'

const $=id=>document.getElementById(id),visible=(id,v)=>$(id).hidden=!v
const add=(parent,tag,text)=>{const e=document.createElement(tag);e.textContent=text;parent.append(e);return e}
const pressed=(el,v)=>el.setAttribute('aria-pressed',v)
const motion=matchMedia('(prefers-reduced-motion: reduce)')
const digest='2c958ed82c4ff3d4b93fa6c7c942ba822a49db752483c5665b598e9ff0724437'
const time=t=>new Date(t).toISOString().slice(0,19)
const fmt=n=>n<1000?n+' ns':n<1e6?(n/1000).toFixed(2)+' µs':(n/1e6).toFixed(2)+' ms'
const canvas=$('screen'),space=$('space')
let all=[],shown=[],current,selected,engine,cast,replay,wide=false,fly=false
let tick=0,playing=false,last=0,yaw=0,pitch=24,distance=20,center=[0,0,0]
const positions={dispatch:[-5,0,0],notify:[0,1,-2],ARITH:[3.2,0,1],'arith.loop':[6.1,.3,0]}
const colors={java:[.48,.53,1],cobench:[.18,.88,.78],python:[.97,.75,.36]}
const id=s=>s.traceId+'/'+s.spanId
const extras=new Map()
function trace(data){
 const spans=data.spans
 const lo=BigInt(spans[0].startNs),hi=spans.reduce((x,s)=>BigInt(s.endNs)>x?BigInt(s.endNs):x,lo)
 const part=n=>Number((BigInt(n)-lo)*1000000n/(hi-lo||1n))
 for(const s of spans){
  s.start=part(s.startNs);s.end=part(s.endNs)
  s.parent=spans.find(p=>p.spanId===s.parentSpanId)
  s.at=positions[s.name]
  if(s.name==='ARITH')extras.set(id(s),'Fleet')
  if(s.name==='arith.loop')extras.set(id(s),'Paragraph')
  if(s.name==='notify')extras.set(id(s),'Database')
 }
 return {spans,ms:data.capture,errors:spans.filter(s=>s.status===2).length,
   events:[...new Set(spans.flatMap(s=>[s.start,s.end]))].sort((a,b)=>a-b),
   key:spans[0].traceId,duration:Number(hi-lo)}
}
async function start(){
 visible('app',false);visible('retry',false);visible('notice',true)
 $('notice').textContent='Checking fixture integrity…'
 try{
 const bytes=await (await fetch('./capture.json',{cache:'no-store'})).arrayBuffer()
 const hash=Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',bytes)),v=>v.toString(16).padStart(2,'0')).join('')
 if(hash!==digest)throw Error('Capture checksum mismatch')
 all=JSON.parse(new TextDecoder().decode(bytes)).map(trace)
 const res=await fetch('./state/REPLAY.cob')
 if(!res.ok)throw Error('Replay program unavailable')
 replay=run(await res.text(),{},'REPLAY.cob')
 }catch(e){all=[];current=selected=null;$('notice').textContent='Could not load verified capture. '+e.message+' · See Examples below.';visible('retry',true);return}
 visible('notice',false);visible('app',true)
 clear()
 if(!canvas.getContext('webgl2',{antialias:true})){fallback();return}
 try{
 const sources=await loadSources()
 engine=await createEngine(canvas,{sources,ground:false,sky:false,antialias:true})
 cast=createCast({1:ball(11,24,16),2:ball(10,20,14),3:ring(1.32,1.5,15),4:ship()},[
 {name:'WORLDS',shape:1,cap:12},{name:'STARS',shape:2,cap:3},{name:'RINGS',shape:3,cap:4},{name:'FLEET',shape:4,cap:20}])
 engine.stage.hold(cast.held());engine.build(cast.passes(sources))
 draw();window.sceneReady=true
 }catch(e){console.error(e);fallback()}
}
function fallback(){engine=null;visible('fallback',true);visible('screen',false);$('labels').replaceChildren();$('paths').replaceChildren()}
canvas.addEventListener('webglcontextlost',e=>{e.preventDefault();fallback()})
function clear(){
 $('from').value=time(all[0].ms-1000);$('to').value=time(all.at(-1).ms+1000)
 $('query').value='';$('errors').checked=false;filter()
}
function filter(){
 const q=$('query').value.toLowerCase(),lo=$('from').valueAsNumber,hi=$('to').valueAsNumber
 shown=all.filter(t=>t.ms>=lo&&t.ms<hi&&(!$('errors').checked||t.errors)&&
 [t.key,...t.spans.flatMap(s=>[s.name,s.service])].some(s=>s.toLowerCase().includes(q)))
 $('count').textContent=shown.length+' of '+all.length
 $('traces').replaceChildren()
 for(const t of shown){
  const b=add($('traces'),'button','')
  add(b,'strong',time(t.ms).slice(11)+' UTC');add(b,t.errors?'em':'span',t.errors?'! Error':'OK')
  add(b,'code',t.key);add(b,'span',t.spans.length+' spans');add(b,'span',fmt(t.duration))
  add(b,'i','').style.width=100*t.duration/Math.max(...shown.map(v=>v.duration))+'%'
  b.onclick=()=>choose(t)
 }
 choose(shown.includes(current)?current:shown[0])
}
function choose(t){
 pause();tick=0;current=t;selected=t?.spans[0]
 for(const [n,b] of [...$('traces').children].entries())pressed(b,shown[n]===t)
 $('summary').textContent=t?t.spans.length+' spans · '+t.errors+' errors · '+fmt(t.duration):'No matches'
 $('bars').replaceChildren();$('details').replaceChildren()
 for(const el of [space,$('legend'),document.querySelector('.play')])el.hidden=!t||(el===$('legend')&&!wide)
 if(!t){$('labels').replaceChildren();$('paths').replaceChildren();return}
 for(const s of t.spans){
  const b=add($('bars'),'button','')
  if(s.status===2)b.className='err'
  const key=add(b,'div',s.name);add(key,'br','');add(key,'span',s.service)
  const track=add(b,'div','');track.className='track'
  const bar=add(track,'i','');bar.style.width=(s.end-s.start)/10000+'%';bar.style.marginLeft=s.start/10000+'%'
  add(b,s.status===2?'em':'span',(s.status===2?'Error · ':'')+fmt(+s.durationNs))
  b.onclick=()=>select(s)
 }
 home();select(selected)
}
function select(s){
 if(!s)return
 selected=s
 for(const [n,b] of [...$('bars').children].entries())pressed(b,current.spans[n]===s)
 const calls=current.spans.filter(p=>p.parent===s).map(p=>p.name)
 $('details').replaceChildren()
 add($('details'),'strong',s.service+' / '+s.name+(s.status===2?' · ERROR':''))
 add($('details'),'div',s.durationNs+' ns · '+s.startNs+' → '+s.endNs)
 add($('details'),'div','From '+(s.parent?.name||(s.parentSpanId?'missing parent':'trace root'))+'  /  Calls '+(calls.join(', ')||'none'))
 add($('details'),'code','Span '+s.spanId)
 draw()
}
function mode(expand){
 wide=expand;pressed($('dash'),!wide);pressed($('universe'),wide)
 space.classList.toggle('preview',!wide);visible('camera',wide);visible('legend',wide&&!!current)
 $('mode').textContent=wide?'Service universe':'Span waterfall'
 home()
}
function svg(tag,props){
 const e=document.createElementNS('http://www.w3.org/2000/svg',tag)
 for(const [k,v] of Object.entries(props))e.setAttribute(k,v)
 $('paths').append(e)
}
function label(at,text,shift){
 const p=engine.pin(at);if(!p.inside)return
 const e=add($('labels'),'span',text)
 e.style.left=p.x+'px';e.style.top=p.y+shift+'px'
}
function draw(){
 if(!current)return
 $('clock').textContent=fmt(Math.round(tick*current.duration/1e6))
 $('seek').value=tick;$('bars').style.setProperty('--tick',tick/1e4+'%')
 if(!engine)return
 const w=canvas.clientWidth,h=canvas.clientHeight
 if(!w||!h)return
 engine.camera({lookAt:center,distance:distance*Math.max(1,1.14*h/w),yaw,pitch,fov:44,near:.1,far:200,drift:0,now:true})
 engine.setLights([{kind:'sun',at:[-.5,.75,.6],tint:[1,.92,1],power:2.4},
 {kind:'point',at:[1,3,0],tint:[.32,.6,1],power:30,reach:15}])
 engine.begin(tick/1e6);cast.clear()
 $('paths').replaceChildren();$('labels').replaceChildren()
 const seen=new Set()
 for(const s of current.spans){
  const [x,y,z]=s.at
  Object.assign(replay.L,{START_AT:s.start,STOP_AT:s.end,TICK_NOW:tick});replay.RUN()
  const active=replay.L.PHASE_ID===1,progress=replay.L.POSITION_PCT/100
  const tint=s.status===2?[1,.2,.22]:colors[s.service]
  if(!seen.has(s.service)){
   seen.add(s.service)
   const star=[x-.78,y+.62,z-1.5]
   cast.put('STARS',star,{size:.34,tint:colors[s.service],glow:1,id:s})
   if(wide)label(star,'✦ '+s.service,-26)
  }
  const radius=.52+Math.min(.54,Number(s.durationNs)/current.duration*.54)
  cast.put('WORLDS',s.at,{id:s,size:radius,tint,glow:active ? .35 : .03})
  if(s===selected)cast.put('RINGS',s.at,{id:s,size:radius,tint:[.57,.98,.82],glow:.4})
  const point=engine.pin(s.at)
  if(!point.ahead)continue
  const r=Math.abs(engine.pin([x,y+radius,z]).y-point.y)
  label(s.at,(s.status===2?'! ':'')+s.name,Math.round(r+3))
  if(s.status===2)svg('circle',{cx:point.x,cy:point.y,r:r+6,fill:'none',stroke:'#ff837c','stroke-width':2,'stroke-dasharray':'9 6'})
  if(s.parent){
   const p=engine.pin(s.parent.at)
   if(p.ahead)svg('line',{x1:p.x,y1:p.y,x2:point.x,y2:point.y,stroke:'#97b9ff','stroke-opacity':.62,'stroke-dasharray':'3 5'})
   if(active)cast.put('FLEET',s.at.map((v,i)=>v*progress+s.parent.at[i]*(1-progress)),{size:.28,id:s,tint,glow:1})
  }
  if(wide&&$('extras').checked&&extras.has(id(s))){
   const extra=extras.get(id(s)),at=[x,y-1.8,z+1]
   label(at,extra,8)
   if(extra==='Fleet')for(let i=-1;i<=1;i++)cast.put('FLEET',[x+i*.52,y-1.8,z+1],{size:.21,id:s,tint})
   else cast.put('WORLDS',at,{size:.23,id:s,tint,glow:.4})
  }
 }
 engine.end(cast.values())
}
function home(){fly=false;yaw=0;pitch=22;distance=wide?18:12;center=[0,0,0];$('fly').textContent='Fly';draw()}
function pause(){playing=false}
function frame(now){
 if(!playing||!current)return
 tick=Math.min(1e6,tick+Math.round((now-last)*100));last=now;draw()
 if(tick===1e6)pause();else requestAnimationFrame(frame)
}
function reduced(){if(motion.matches)pause();$('play').disabled=motion.matches}
motion.onchange=reduced;reduced()
$('play').onclick=()=>{if(playing)return;if(tick===1e6)tick=0;playing=true;last=performance.now();requestAnimationFrame(frame)}
$('pause').onclick=pause
$('step').onclick=()=>{pause();tick=current.events.find(t=>t>tick)??0;select(current.spans.find(s=>s.start===tick)||current.spans.find(s=>s.end===tick))}
$('reset').onclick=()=>{pause();tick=0;home();select(current.spans[0])}
$('seek').oninput=e=>{pause();tick=Number(e.target.value);draw()}
$('dash').onclick=()=>mode(false);$('universe').onclick=()=>mode(true)
$('home').onclick=home;$('focus').onclick=()=>{center=[...selected.at];distance=6;draw()}
$('fly').onclick=()=>{fly=!fly;$('fly').textContent=fly?'Orbit':'Fly';canvas.focus()}
$('extras').onchange=draw;$('clear').onclick=clear;$('retry').onclick=start
for(const key of ['query','from','to','errors'])$(key).oninput=filter
let down
canvas.onpointerdown=e=>{down=[e.clientX,e.clientY,yaw,pitch];canvas.setPointerCapture(e.pointerId)}
canvas.onpointermove=e=>{if(!down)return;yaw=down[2]+(down[0]-e.clientX)*.4;pitch=Math.max(-70,Math.min(80,down[3]+(e.clientY-down[1])*.4));draw()}
canvas.onpointerup=e=>{
 if(down&&Math.hypot(e.clientX-down[0],e.clientY-down[1])<6)select(engine.pick(cast,e.offsetX,e.offsetY,{slack:8})?.id)
 down=null
}
canvas.onpointercancel=()=>down=null
canvas.onkeydown=e=>{
 const key=e.key.toLowerCase()
 if(key==='escape'){home();$('fly').focus();return}
 if(!['arrowleft','arrowright','arrowup','arrowdown','w','a','s','d'].includes(key))return
 e.preventDefault();yaw+=(key==='arrowright'?8:key==='arrowleft'?-8:0)
 pitch=Math.min(80,Math.max(-70,pitch+(key==='arrowup'?5:key==='arrowdown'?-5:0)))
 if(fly){
 const rad=yaw*Math.PI/180,f=key==='w'?-1:key==='s'?1:0,d=key==='a'?-1:key==='d'?1:0
 center[0]+=Math.cos(rad)*d+Math.sin(rad)*f;center[2]+=Math.cos(rad)*f-Math.sin(rad)*d
 }
 draw()
}
new ResizeObserver(draw).observe(space)
mode(false);start()
