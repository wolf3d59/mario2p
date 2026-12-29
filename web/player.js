// The player: the patched cartridge in the page, two players. The layout, the sound and the television picture
// are those of https://fireflyk64.github.io/fsub/nes/, and so is the emulator: Mesen (GPL v3) compiled to
// WebAssembly, loaded from there when Play is pressed. Nothing of it is in this repository.
const EMULATOR = "https://fireflyk64.github.io/fsub/nes/";
const player = (() => {
const BIT={B:0,select:2,start:3,up:4,down:5,left:6,right:7,A:8}, KEYS=Object.keys(BIT);
const $=id=>document.getElementById(id);
const box=$('play'), msg=$('pmsg'), cv=$('pscreen'), gv=$('pcrt'), cx=cv.getContext('2d'), help=$('phelp');
let note='', noteUntil=0, running=false, emu=null, loading=null, title='', fps=60.0988, frameNo=0;
const say=(t,ms=2500)=>{note=t; noteUntil=performance.now()+ms;};

// ---- Sound: the core's 16-bit stereo, queued in an AudioWorklet. Made at the first Play (a click: browsers ask for one).
let ac=null, rate=48000, node=null, queued=0, queuedAt=0, sent=0;
const RATES=[11025,22050,44100,48000,96000];
const makeSound=async()=>{
  if(ac) return;
  try{ac=new (window.AudioContext||window.webkitAudioContext)({sampleRate:48000,latencyHint:'interactive'});}
  catch(err){try{ac=new (window.AudioContext||window.webkitAudioContext)();}catch(err2){return;}}
  rate=RATES.includes(ac.sampleRate)?ac.sampleRate:48000;
  if(!ac.audioWorklet||rate!==ac.sampleRate) return;
  const WORKLET=`class Q extends AudioWorkletProcessor{
  constructor(){super(); this.q=[]; this.off=0; this.n=0; this.k=0; this.f=0; this.a=[0,0]; this.b=[0,0]; this.port.onmessage=e=>{this.q.push(e.data); this.n+=e.data.length>>1;
    while(this.n>${Math.round(rate*0.25)}){const b=this.q.shift(); this.n-=(b.length-this.off)>>1; this.off=0;}};}
  process(_,outs){const L=outs[0][0], R=outs[0][1]||L;
    // Played up to half a percent faster or slower to keep about 70 ms in hand: the screen sets the pace, the sound follows.
    const want=${Math.round(rate*0.07)}, step=1+Math.max(-0.005,Math.min(0.005,(this.n-want)/want*0.01));
    for(let i=0;i<L.length;i++){ this.f+=step;
      while(this.f>=1){ this.f--; const o=this.a; this.a=this.b; this.b=o; const b=this.q[0];
        if(!b){o[0]=o[1]=0; continue;}
        o[0]=b[this.off]/32768; o[1]=b[this.off+1]/32768; this.off+=2; this.n--; if(this.off>=b.length){this.q.shift(); this.off=0;} }
      L[i]=this.a[0]+(this.b[0]-this.a[0])*this.f; R[i]=this.a[1]+(this.b[1]-this.a[1])*this.f; }
    if(++this.k%4===0) this.port.postMessage(this.n);
    return true;}}
registerProcessor('q',Q);`;
  try{
    await ac.audioWorklet.addModule(URL.createObjectURL(new Blob([WORKLET],{type:'text/javascript'})));
    node=new AudioWorkletNode(ac,'q',{outputChannelCount:[2]}); node.connect(ac.destination);
    node.port.onmessage=e=>{queued=e.data; queuedAt=performance.now(); sent=0;};
  }catch(err){console.warn('no sound:',err);} };
const soundOn=()=>node&&ac.state==='running';
const level=()=>queued+sent-Math.max(0,performance.now()-queuedAt)*rate/1000;   // (samples waiting to be played)
const unlock=()=>{if(running&&ac&&ac.state!=='running') ac.resume().catch(()=>{});};
for(const t of ['pointerdown','keydown','touchend','click']) addEventListener(t,unlock,true);

// ---- The console.
const loadEmulator=()=>loading||(loading=new Promise((ok,no)=>{
  const s=document.createElement('script'); s.src=EMULATOR+'mesen.js'; s.crossOrigin='anonymous'; s.onload=ok; s.onerror=()=>no(new Error('the emulator did not load from fireflyk64.github.io'));
  document.head.appendChild(s);}).then(()=>Mesen({locateFile:f=>EMULATOR+f})).then(m=>{m._nes_init(rate); return m;}).catch(err=>{loading=null; throw err;}));
let solo=false;                                    // one player: nothing about Luigi's side
const start=async(rom,name,one)=>{ solo=!!one; help.classList.toggle('solo',solo);
  box.hidden=false; document.body.classList.add('playing'); title=name; msg.textContent='Loading the emulator…'; running=true;
  history.pushState({play:1},'');
  try{
    await makeSound(); unlock();
    const m=await loadEmulator(); if(!running) return;
    const p=m._malloc(rom.length); m.HEAPU8.set(rom,p);
    const okay=m._nes_load(p,rom.length); m._free(p); if(!okay) throw new Error('the emulator refused this ROM');
    fps=rom[9]&1?50.007:39375000/655171;           // the European game runs at 50 frames a second
    emu=m; applySkin(); for(const s of seats){s.held={}; s.until={}; s.cur=-1;} luigiAt=-1e9; last=performance.now(); acc=0; say('Press Start (Enter)',6000); requestAnimationFrame(tick);
  }catch(err){console.error(err); running=false; msg.textContent='Could not start: '+err.message+'. The patched game can still be downloaded and played in any emulator.';} };
const leave=()=>{ running=false; emu=null; box.hidden=true; showHelp(false); document.body.classList.remove('playing');
  if(document.fullscreenElement) document.exitFullscreen().catch(()=>{}); if(ac) ac.suspend().catch(()=>{}); };
const back=()=>{ if(history.state&&history.state.play) history.back(); else leave(); };
addEventListener('popstate',()=>{if(!box.hidden) leave();});

// ---- The players: a keyboard side each, a gamepad each; the touch pad is Mario's.
const seats=[
  {keys:{ArrowUp:'up',ArrowDown:'down',ArrowLeft:'left',ArrowRight:'right',Enter:'A',NumpadEnter:'A',Period:'A',ShiftRight:'B',Comma:'B',Backspace:'start',KeyP:'start',Backslash:'select',
         Numpad8:'up',Numpad2:'down',Numpad5:'down',Numpad4:'left',Numpad6:'right'}},
  {keys:{KeyW:'up',KeyS:'down',KeyA:'left',KeyD:'right',KeyG:'A',KeyF:'B',Tab:'start',KeyQ:'select'}}];
for(const s of seats) Object.assign(s,{held:{},pad:{},touch:{},until:{},cur:-1});
// A press lasts two frames at least: a quick tap can come and go between two of them.
const press=(s,k)=>{s.until[k]=frameNo+2;};
const apply=()=>{ if(!emu) return; seats.forEach((s,i)=>{ let b=0; const on={}; for(const c in s.held) on[s.held[c]]=1;
  for(const k of KEYS) if(on[k]||s.pad[k]||s.touch[k]||s.until[k]>frameNo) b|=1<<BIT[k];
  if(b!==s.cur){s.cur=b; emu._nes_pad(i,b);} }); };
// Mario's keys are all on the right and Luigi's all on the left, for two people at one keyboard.  X, Z and Space lie
// under Luigi's hand, so they are Mario's only while nobody has used Luigi's keys for a while.
const SOLO={KeyX:'A',Space:'A',KeyZ:'B'}; let luigiAt=-1e9;
const seatOf=c=>c in SOLO?seats[0]:seats.find(s=>c in s.keys);
const onTitle=()=>{try{return emu.HEAPU8[emu._nes_ram()+0x770]===0;}catch(err){return false;}};      // (OperMode)
const meaning=(s,c)=>c in SOLO?performance.now()-luigiAt>20000?SOLO[c]:null:/Enter$/.test(c)&&onTitle()?'start':s.keys[c];
const showHelp=on=>{help.hidden=!on; $('phelpBtn').classList.toggle('on',on);};
const toggleFS=()=>{try{ if(document.fullscreenElement||document.webkitFullscreenElement) (document.exitFullscreen||document.webkitExitFullscreen).call(document);
  else {const f=box.requestFullscreen||box.webkitRequestFullscreen; if(f) f.call(box); else say('No full screen here',3000);} }catch(err){}};
addEventListener('keydown',ev=>{ if(box.hidden||ev.ctrlKey||ev.metaKey||ev.altKey) return;
  if(ev.code==='Escape'){ if(!help.hidden) showHelp(false); else back(); ev.preventDefault(); return;}
  const s=seatOf(ev.code); if(!s) return; ev.preventDefault(); if(ev.repeat||!emu) return;
  if(s===seats[1]) luigiAt=performance.now(); const k=meaning(s,ev.code); if(k){s.held[ev.code]=k; press(s,k); apply();} });
addEventListener('keyup',ev=>{ const s=seatOf(ev.code); if(!s||!(ev.code in s.held)) return; ev.preventDefault(); delete s.held[ev.code]; apply();});
addEventListener('blur',()=>{for(const s of seats) s.held={}; apply();});
$('phelpBtn').addEventListener('click',()=>showHelp(help.hidden)); $('phelpClose').addEventListener('click',()=>showHelp(false));
$('pfs').addEventListener('click',toggleFS); $('pback').addEventListener('click',back);
$('preset').addEventListener('click',()=>{if(emu){emu._nes_reset(); say('Reset');}});
box.addEventListener('click',ev=>{const b=ev.target.closest&&ev.target.closest('button'); if(b) b.blur();});   // (Space and Enter are the game's)
const pollPads=()=>{ const pads=[...(navigator.getGamepads?navigator.getGamepads():[])].filter(g=>g&&g.connected);
  seats.forEach((s,i)=>{const g=pads[i], p={};
    if(g){const B=n=>g.buttons[n]&&g.buttons[n].pressed;
      if(B(0)||B(2)) p.B=1; if(B(1)||B(3)) p.A=1; if(B(8)) p.select=1; if(B(9)) p.start=1;
      if(B(12)) p.up=1; if(B(13)) p.down=1; if(B(14)) p.left=1; if(B(15)) p.right=1;
      const x=g.axes[0]||0, y=g.axes[1]||0; if(y<-0.5) p.up=1; if(y>0.5) p.down=1; if(x<-0.5) p.left=1; if(x>0.5) p.right=1;}
    s.pad=p;}); };
addEventListener('gamepadconnected',()=>{ if(!box.hidden){const n=[...navigator.getGamepads()].filter(g=>g&&g.connected).length; say(solo?'Controller connected':n>1?'Two controllers: the first is Mario, the second Luigi':'Controller connected: Mario',4000);} });
const touch=seats[0].touch;
for(const b of box.querySelectorAll('button[data-k]')){ const k=b.dataset.k, ids=new Set();
  const up=ev=>{ids.delete(ev.pointerId); if(!ids.size){delete touch[k]; b.classList.remove('on'); apply();}};
  b.addEventListener('pointerdown',ev=>{ids.add(ev.pointerId); touch[k]=1; press(seats[0],k); b.classList.add('on'); apply(); ev.preventDefault();});
  for(const t of ['pointerup','pointercancel','pointerleave']) b.addEventListener(t,up); }
{ const st=$('pstick'); let id=null;
  const set=ev=>{ for(const k of ['left','right','up','down']) delete touch[k];
    if(ev){ const r=st.getBoundingClientRect(), x=(ev.clientX-(r.left+r.width/2))/r.width, y=(ev.clientY-(r.top+r.height/2))/r.height, a=Math.abs(x), c=Math.abs(y);
      if(a>0.06&&a>c*0.45) touch[x<0?'left':'right']=1; if(c>0.12&&c>a*0.9) touch[y<0?'up':'down']=1; }
    for(const e of st.querySelectorAll('[data-side]')) e.classList.toggle('on',!!touch[e.dataset.side]); apply();};
  st.addEventListener('pointerdown',ev=>{id=ev.pointerId; st.setPointerCapture(id); set(ev); ev.preventDefault();});
  st.addEventListener('pointermove',ev=>{if(ev.pointerId===id) set(ev);});
  for(const t of ['pointerup','pointercancel','lostpointercapture']) st.addEventListener(t,ev=>{if(ev.pointerId===id){id=null; set(null);}}); }
for(const t of ['contextmenu','selectstart','dragstart','gesturestart']) box.addEventListener(t,ev=>{if(!help.contains(ev.target)) ev.preventDefault();});

// ---- The picture: CRT (the composite signal on an 80s tube, WebGL 2), TV (Mesen's NTSC filter, flat) or sharp.
const SKINS={crt:{name:'CRT',ntsc:'Composite (Blargg)'},tv:{name:'TV',ntsc:'Composite (Blargg)'},sharp:{name:'Sharp',ntsc:'Disabled'}};
const CRT_FS=`#version 300 es
precision highp float;
uniform sampler2D src; uniform vec2 outSize; uniform float time,lines,ppl;
out vec4 frag;
const vec2 TUBE=vec2(0.955), PIC=vec2(0.85,0.93);
vec3 lin(vec3 c){return pow(c,vec3(2.2));}
vec3 tap(vec2 p){return lin(textureLod(src,p,0.0).rgb);}
vec3 row(float v,float x,float cv){return vec3(tap(vec2(x+cv,v)).r,tap(vec2(x,v)).g,tap(vec2(x-cv,v)).b);}
vec3 beam(vec3 c,float d){vec3 z=d/mix(vec3(0.2),vec3(0.36),sqrt(c)); return c*exp(-0.5*z*z);}
float hash(vec2 p){return fract(sin(dot(p,vec2(12.9898,78.233)))*43758.5453);}
void main(){
  vec2 q=gl_FragCoord.xy/outSize*2.0-1.0; q.y=-q.y;
  vec2 t=q*(1.0+vec2(0.075,0.095)*q.yx*q.yx);
  float px=2.0/outSize.y;
  vec2 ar=vec2(4.0/3.0,1.0); float r=0.09;
  vec2 e=abs(t*ar)-(TUBE*ar-r);
  float d=length(max(e,0.0))+min(max(e.x,e.y),0.0)-r;
  float glass=1.0-smoothstep(-px,px,d);
  vec3 col=vec3(0.0);
  if(glass>0.0){
    vec2 p=t/PIC*0.5+0.5;
    float scan=smoothstep(1.6,3.2,ppl);
    float yl=p.y*lines-0.5, base=floor(yl), f=yl-base, cv=t.x*0.0016;
    vec3 c0=row((base+0.5)/lines,p.x,cv), c1=row((base+1.5)/lines,p.x,cv);
    vec3 lit=mix(mix(c0,c1,smoothstep(0.0,1.0,f)),(beam(c0,f)+beam(c1,1.0-f))*1.5,scan);
    vec2 inP=smoothstep(vec2(0.0),vec2(0.004,0.002),p)*smoothstep(vec2(0.0),vec2(0.004,0.002),1.0-p);
    lit*=inP.x*inP.y;
    float mS=clamp(floor(ppl/4.0),1.0,3.0), mStr=mix(0.1,0.26,smoothstep(2.0,4.5,ppl));
    vec2 fc=floor(gl_FragCoord.xy/mS); float k=mod(fc.x,3.0);
    vec3 m=vec3(1.0-mStr)+mStr*vec3(1.0-step(0.5,k),step(0.5,k)*(1.0-step(1.5,k)),step(1.5,k));
    if(mod(fc.y+2.0*mod(floor(fc.x/3.0),2.0),4.0)<1.0) m*=1.0-mStr*0.7*smoothstep(3.0,5.0,ppl);
    m=mix(m,vec3(1.0),clamp(dot(lit,vec3(0.3,0.5,0.2))-0.55,0.0,0.45));
    lit*=m/(1.0-mStr*0.72);
    vec2 pc=clamp(p,0.0,1.0);
    vec3 glow=lin(textureLod(src,pc,3.0).rgb)*0.55+lin(textureLod(src,pc,5.0).rgb)*0.45;
    glow*=exp(-10.0*length(max(abs(p-0.5)-0.5,0.0)));
    col=lit+glow*0.13;
    col*=(1.0-0.2*t.x*t.x)*(1.0-0.26*t.y*t.y);
    col*=1.0-0.035*(0.5+0.5*sin(p.y*4.4-time*1.3));
    col=pow(clamp(col,0.0,1.0),vec3(1.0/2.2));
    col=max(col,vec3(0.042,0.047,0.045));
    col+=(hash(gl_FragCoord.xy+fract(time*7.31)*311.0)-0.5)*0.03;
    col+=0.055*exp(-5.0*length((q-vec2(-0.48,-0.56))*vec2(0.85,1.7)));
    col*=0.55+0.45*smoothstep(0.0,-0.035,d);
  }
  vec3 bez=vec3(0.067)+vec3(0.05)*smoothstep(0.035,0.0,d)*(0.6-0.4*q.y);
  frag=vec4(mix(bez,col,glass),1.0);
}`;
let crt=null;   // {gl, u, tex, tw, th, cw, ch}
const makeCrt=()=>{
  const gl=gv.getContext('webgl2',{alpha:false,antialias:false,depth:false,stencil:false,powerPreference:'high-performance'});
  if(!gl||gl.isContextLost()) return null;
  const sh=(type,src)=>{const o=gl.createShader(type); gl.shaderSource(o,src); gl.compileShader(o);
    if(!gl.getShaderParameter(o,gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(o)); return o;};
  const prog=gl.createProgram();
  gl.attachShader(prog,sh(gl.VERTEX_SHADER,'#version 300 es\nvoid main(){vec2 v=vec2(gl_VertexID==1?3.0:-1.0,gl_VertexID==2?3.0:-1.0);gl_Position=vec4(v,0.0,1.0);}'));
  gl.attachShader(prog,sh(gl.FRAGMENT_SHADER,CRT_FS)); gl.linkProgram(prog);
  if(!gl.getProgramParameter(prog,gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(prog));
  gl.useProgram(prog); gl.bindVertexArray(gl.createVertexArray());
  const tex=gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D,tex);
  gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MIN_FILTER,gl.LINEAR_MIPMAP_LINEAR);
  gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MAG_FILTER,gl.LINEAR);
  gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_WRAP_S,gl.CLAMP_TO_EDGE); gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_WRAP_T,gl.CLAMP_TO_EDGE);
  const u={}; for(const n of ['src','outSize','time','lines','ppl']) u[n]=gl.getUniformLocation(prog,n);
  gl.uniform1i(u.src,0); gl.uniform1f(u.lines,240);
  return {gl,u,tex,tw:0,th:0,cw:gv.width||640,ch:gv.height||480};
};
const tryCrt=()=>{try{crt=makeCrt();}catch(err){console.warn('no CRT picture:',err); crt=null;}};
const sizeCrt=(w,h)=>{const k=Math.min(1,Math.sqrt(4.2e6/(w*h||1))); if(crt){crt.cw=Math.max(64,Math.round(w*k)); crt.ch=Math.max(48,Math.round(h*k));}};
if(window.ResizeObserver) new ResizeObserver(es=>{const en=es[es.length-1], dpr=devicePixelRatio||1; if(en.contentRect.width) sizeCrt(en.contentRect.width*dpr,en.contentRect.height*dpr);}).observe(gv);
const drawCrt=fresh=>{ const {gl,u}=crt, m=emu, w=m._nes_fb_w(), h=m._nes_fb_h();
  if(fresh){ const px=new Uint8Array(m.HEAPU8.buffer,m._nes_fb(),w*h*4);
    if(w!==crt.tw||h!==crt.th){gl.texImage2D(gl.TEXTURE_2D,0,gl.RGBA8,w,h,0,gl.RGBA,gl.UNSIGNED_BYTE,px); crt.tw=w; crt.th=h;}
    else gl.texSubImage2D(gl.TEXTURE_2D,0,0,0,w,h,gl.RGBA,gl.UNSIGNED_BYTE,px);
    gl.generateMipmap(gl.TEXTURE_2D); }
  if(gv.width!==crt.cw||gv.height!==crt.ch){gv.width=crt.cw; gv.height=crt.ch;}
  gl.viewport(0,0,gv.width,gv.height);
  gl.uniform2f(u.outSize,gv.width,gv.height); gl.uniform1f(u.ppl,gv.height*0.93/240);
  gl.uniform1f(u.time,(performance.now()/1000)%1000);
  gl.drawArrays(gl.TRIANGLES,0,3); };
let want='crt', skin='crt'; try{const v=localStorage.getItem('mario2p:picture'); if(SKINS[v]) want=v;}catch(err){}
const applySkin=()=>{ if(!crt) tryCrt(); skin=want==='crt'&&!crt?'tv':want;
  box.classList.toggle('tv',skin==='tv'); box.classList.toggle('crt',skin==='crt'); cv.hidden=skin==='crt'; gv.hidden=skin!=='crt';
  if(crt){const r=gv.getBoundingClientRect(), d=devicePixelRatio||1; if(r.width) sizeCrt(r.width*d,r.height*d);}
  const k=emu.stringToNewUTF8('mesen_ntsc_filter'), v=emu.stringToNewUTF8(SKINS[skin].ntsc); emu._nes_var(k,v); emu._free(k); emu._free(v); };
$('pskin').addEventListener('click',()=>{ if(!emu) return; const o=['crt','tv','sharp'].filter(k=>k!=='crt'||crt); want=o[(o.indexOf(skin)+1)%o.length]; slowWas=-1;
  try{localStorage.setItem('mario2p:picture',want);}catch(err){} applySkin(); say('Picture: '+SKINS[skin].name);});
gv.addEventListener('webglcontextlost',ev=>{ev.preventDefault(); crt=null; if(emu&&skin==='crt'){skin='tv'; cv.hidden=false; gv.hidden=true; box.classList.replace('crt','tv');}});
gv.addEventListener('webglcontextrestored',()=>{if(emu) applySkin();});
let img=null;
const draw=()=>{ if(skin==='crt'&&crt){drawCrt(true); return;}
  const m=emu, w=m._nes_fb_w(), h=m._nes_fb_h(); if(cv.width!==w||cv.height!==h){cv.width=w; cv.height=h; img=null;}
  if(!img) img=cx.createImageData(w,h); img.data.set(new Uint8Array(m.HEAPU8.buffer,m._nes_fb(),w*h*4)); cx.putImageData(img,0,0);};

// ---- The frames: one for each refresh of a 60 Hz screen, so that a jump always takes the same time; on other screens
// as the clock says.  A refresh the browser dropped is made up at once.  The sound adapts (see the worklet).
const coarse=matchMedia('(pointer:coarse)').matches;
let acc=0, last=0, errors=0, period=1000/60, filling=true;
const due=dt=>{ const step=1000/fps; if(dt>2&&dt<40) period+=(Math.min(dt,25)-period)*0.05;       // the screen's refresh time, smoothed
  let n; if(Math.abs(period-step)<1.2){ n=Math.max(1,Math.round(dt/period)); acc=0.5; } else { acc+=Math.max(0,dt)/step; n=Math.floor(acc); acc-=n; }
  if(soundOn()){ const s=level()/rate; if(s<0.01) filling=true; else if(s>0.07) filling=false; if(filling) n++; else if(s>0.2) n=0; }
  return Math.min(4,n); };
// The television picture is too much for some graphics chips: if refreshes come slowly, try the plain one, and keep it if that helps.
let slowN=0, slowT=0, slowWas=0;
const watch=dt=>{ if(slowWas<0||document.hidden||dt>=100||(skin!=='crt'&&!slowWas)) return; slowT+=dt; if(++slowN<90) return; const avg=slowT/slowN; slowN=slowT=0;
  if(!slowWas){ if(avg>24){ slowWas=avg; const w=want; want='tv'; applySkin(); want=w; } }
  else { if(avg>slowWas*0.8) applySkin(); slowWas=-1; } };
const frame=()=>{ const m=emu; pollPads(); apply(); m._nes_frame(); frameNo++; const n=m._nes_audio_take();
  if(soundOn()&&n){ const a=new Int16Array(n*2); a.set(new Int16Array(m.HEAP16.buffer,m._nes_audio(),n*2)); node.port.postMessage(a,[a.buffer]); sent+=n; }};
const tick=now=>{ if(!running||!emu) return; requestAnimationFrame(tick);
  const dt=Math.min(now-last,100); last=now;
  try{
    watch(dt); const n=due(dt); for(let i=0;i<n;i++) frame(); if(n) draw();
  }catch(err){ if(errors++<3) console.error(err); }
  const t=performance.now()<noteUntil?note:ac&&ac.state!=='running'?'Sound is off: tap or press a key':coarse?title:solo?'Arrows: move · Enter, X or Space: jump · right Shift or Z: run · P: pause · Esc: back':'Mario: arrows, Enter jump, right Shift run · Luigi: W A S D, G jump, F run · P: pause · Esc: back';
  if(msg.textContent!==t) msg.textContent=t; };
return {start,leave,get emu(){return emu;},get frames(){return frameNo;},get skin(){return skin;},get fps(){return fps;},get sound(){return soundOn();},get queue(){return level()/rate;}};
})();
