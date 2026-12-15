'use strict';
const clamp=(v,lo=0,hi=1)=>Math.min(hi,Math.max(lo,v));
const mix=(a,b,f)=>a+(b-a)*f;
  function fit(c){
    const w=c.clientWidth,h=c.clientHeight,dpr=clamp(window.devicePixelRatio||1,1.5,3);
    if(!w||!h)return null;
    const nx=Math.round(w*dpr),ny=Math.round(h*dpr);
    if(c.width!==nx||c.height!==ny){c.width=nx;c.height=ny}
    const g=c.getContext('2d');g.setTransform(nx/w,0,0,ny/h,0,0);g.clearRect(0,0,w,h);return {g,w,h};
  }
  function court(c,angled,s,t) {
    const page=fit(c); if(!page)return;
    const {g,w,h}=page,f=clamp(w/320,.64,1.5);
    const k=.5*w,L=23.77,D=10.97;
    const header=clamp(h*.18,26,48);
    const fills=(color)=>{g.fillStyle=color;g.fillRect(0,0,w,h)};
    const stroke=(pts,color,weight=1,dash=[])=>{
      if(pts.length<2)return;
      g.beginPath();g.moveTo(...pts[0]);for(let i=1;i<pts.length;i++)g.lineTo(...pts[i]);
      g.lineJoin='round';g.lineCap='round';g.setLineDash(dash);g.strokeStyle=color;g.lineWidth=weight;g.stroke();g.setLineDash([]);
    };
    const fill=(pts,color)=>{
      g.beginPath();pts.forEach(([x,y],i)=>i?g.lineTo(x,y):g.moveTo(x,y));g.closePath();g.fillStyle=color;g.fill();
    };
    const dot=([x,y],r,color,border,bw=1,ry=r)=>{
      g.beginPath();g.ellipse(x,y,r,ry,0,0,2*Math.PI);
      if(color){g.fillStyle=color;g.fill()}
      if(border){g.lineWidth=bw;g.strokeStyle=border;g.stroke()}
    };
    const ramp=(y1,y2,a,b)=>{const grd=g.createLinearGradient(0,y1,0,y2);grd.addColorStop(0,a);grd.addColorStop(1,b);return grd};
    const span=Math.min(.709*w,(h-header)*.866*L/D);
    const mid=(header+h)*.5-1*f;
    const far=header+(h-header)*.16, near=header+(h-header)*.72;
    function map(x,y,z=0) {
      if(!angled)return [k+span*(y/L-.5),mid+span*x/L];
      const u=y/L,p=1+1.06*u;
      return [k+x*(w*.78/D)/p,near-(near-far)*2.06*u/p-z*w*.071/p];
    }
    const rect=(a,b,x,y)=>[map(a,b),map(x,b),map(x,y),map(a,y)];
    const edge=(a,b,x,y,co='#c5daee',th=1)=>stroke([map(a,b),map(x,y)],co,th);

    fills(ramp(0,h,'#121d2e',angled?'#253f62':'#172d49'));
    if(angled) {
      const horizon=far-.06*h;
      g.fillStyle=ramp(horizon,h,'#233d5d','#315986');g.fillRect(0,horizon,w,h-horizon);
      stroke([[0,horizon],[w,horizon]],'#51749e',.65);
      for(let i=-8;i<=8;i++)edge(i*2.743,-3,i*2.743,28.8,'#d0e6ff12',.75);
      for(let i=-1;i<=10;i++)edge(-22,i*2.74,22,i*2.74,'#d0e6ff10',.8);
      fill(rect(-D/2,0,D/2,L),ramp(far,near,'#3b638d','#1a3e67'));
    } else {
      const step=span/12;
      for(let i=-11;i<=11;i++)stroke([[k+i*step,0],[k+i*step,h]],'#a2cfff0c',.8);
      for(let i=-6;i<=6;i++)stroke([[0,mid+step*i],[w,mid+step*i]],'#a2cfff0c',.8);
      fill(rect(-D/2,0,D/2,L),ramp(mid-span*.23,mid+span*.23,'#2a537f','#25466f'));
    }
    fill(rect(-4.115,0,4.115,L),'#548ad21f');
    for(const x of [-D/2,-4.115,4.115,D/2])edge(x,0,x,L,'#d6e7fa',Math.max(.85,1.14*f));
    for(const y of [0,L]){
      edge(-D/2,y,D/2,y,'#e4f0ff',Math.max(.84,1.25*f));
      edge(0,y,0,y===0?.28:L-.28,'#ffffff',1.15*f);
    }
    for(const y of [L/2-6.4,L/2+6.4])edge(-4.115,y,4.115,y,'#d6e7fa',Math.max(.75,f));
    edge(0,L/2-6.4,0,L/2+6.4,'#d6e7fa',Math.max(.8,f));
    const net=(x,z)=>map(x,L/2,z);
    if(angled){
      const top=x=>net(x,.914+.156*(x/5.15)**2);
      fill([net(-5.15,0),net(5.15,0),top(5.15),top(0),top(-5.15)],'#07162ca8');
      for(let x=-5.1;x<=5.15;x+=.18)stroke([net(x,0),top(x)],'#8db2da55',.5);
      for(let z=.12;z<=.9;z+=.24)stroke([net(-5.15,z),net(5.15,z)],'#9bc1e134',.47);
      stroke([net(-5.15,0),net(5.15,0)],'#0b1927',1.7*f);
      stroke(Array.from({length:21},(_,i)=>top((i-10)*.515)),'#dfebf7',1.55*f);
      for(let x of [-5.15,5.15])stroke([net(x,0),top(x)],'#101e2e',3*f);
    } else {
      stroke([net(-5.1,0),net(5.1,0)],'#0b1a2c',3.6*f);
      stroke([net(-5.1,0),net(5.1,0)],'#dae8f5',1.2*f);
      for(const x of [-5.1,5.1])dot(net(x,0),2.1*f,'#e9f5ff','#182c49',.7);
    }
    const vignette=g.createRadialGradient(k,mid,w*.26,k,mid,w*.63);
    vignette.addColorStop(0,'#0d162000');vignette.addColorStop(1,'#060d1b53');fills(vignette);
    // All positions come from a single fitted world-space path. Both
    // projections share the same clock, contact nodes and bounce times.
    if(!s?.segments?.length)return;
    const first=s.segments[0], last=s.segments.at(-1);
    const duration=last.until-first.t;
    const phase=clamp((t-first.t)/duration);
    const ratio=(first.until-first.t)/duration;
    function point(a,floor=false){
      const time=first.t+duration*a;
      const seg=time<=first.until?first:last;
      const {start,end,drag,gravity}=seg,dt=seg.until-seg.t;
      const u=clamp((time-seg.t)/dt);
      const k=Math.log1p(Math.expm1(drag)*u)/drag;
      const x=mix(start[0],end[0],k),y=mix(start[1],end[1],k);
      const z=mix(start[2],end[2],u)+.5*gravity*dt*dt*u*(1-u);
      return map(x,y,floor?0:z);
    }
    const landing=map(...first.end);
    const section=(a,b,flat=false)=>{
      const pts=[];
      for(let j=0;j<=48;j++)pts.push(point(mix(a,b,j/48),flat));
      if(a<ratio&&b>ratio)pts.splice(Math.ceil(48*(ratio-a)/(b-a)),0,landing);
      return pts;
    };
    if(angled)stroke(section(0,phase,true),'#0c294988',Math.max(1,1.8*f),[1,3]);
    if(phase<1)stroke(section(phase,1),'#eeff97d9',Math.max(1.2,1.7*f),[3.6*f,3.85*f]);
    if(s.bounced ?? (s.segments.length===2)){
      const r=f*(angled&&s.r?7.6:6.1);
      dot(landing,r,'#d9fb5518','#e6fa86',1.18*f,angled?r*.49:r);
      dot(landing,r*.35,'#f3ffae',null,1,angled?r*.23:r*.35);
    }
    const start=point(0), ball=point(phase), ground=point(phase,true);
    if(phase>.002){
      const tail=g.createLinearGradient(...start,...ball);
      tail.addColorStop(0,'#cbff5e62');tail.addColorStop(.58,'#caff46e9');tail.addColorStop(1,'#f1ff77');
      const body=section(0,phase),wt=Math.max(1.4,2.3*f);
      stroke(body,'#21331f6a',wt+1.2);stroke(body,tail,wt);
      dot(start,3.2*f,'#264967','#d6ff5e',1.4*f);
    }
    const rad=clamp(f*(angled?4.5+(ball[1]/h-.4)*4.9:4.8),3.2,8);
    if(angled)dot(ground,rad*1.2,'#0515297a',null,1,rad*.39);
    const glow=g.createRadialGradient(...ball,rad*.46,...ball,rad*3.2);
    glow.addColorStop(0,'#cffe57a8');glow.addColorStop(1,'#cffe5700');dot(ball,rad*3.2,glow);
    dot(ball,rad,'#dcff48','#f6ffcf',Math.max(.75,f));dot([ball[0]-.27*rad,ball[1]-.3*rad],rad*.31,'#fdffe3bb');
  }
