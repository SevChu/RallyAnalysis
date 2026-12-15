'use strict';
window.mount = state => {
  const active=!!state.src;
  const data=state.analysis;
  window.RALLY=data || {total:state.duration || 1,peaks:[],shots:[]};
  const offset=RALLY.offset||0;
  const bridge=(action,args={})=>window.webkit.messageHandlers.rally.postMessage({action,...args});
  const create=(tag,text,cls)=>{const node=document.createElement(tag);node.textContent=text;if(cls)node.className=cls;return node};

  const one=s=>document.querySelector('.rs-'+s);
  const all=s=>Array.from(document.querySelectorAll('.rs-'+s));
  const movie=document.querySelector('video'), play=one('play'), slider=one('slider'), track=one('track');
  const players=all('player'), views=all('court'), needle=one('needle'), wave=one('wave');
  const speed=one('current'), stamp=one('clock').firstElementChild;
  const {total,peaks:audioPeaks,shots}=RALLY;
  let en=!!state.english;
  const t=(zh,english)=>en?english:zh;
  // Bind only the app's static labels. Never translate names, filenames or model output.
  const labels=[];
  for(const node of document.querySelectorAll('[data-en],[data-title-en],[data-label-en]')){
    const d=node.dataset;
    if(d.en){
      const text=[...node.childNodes].find(v=>v.nodeType===Node.TEXT_NODE&&v.data.trim());
      const original=text.data;
      labels.push(()=>{text.data=t(original,d.en)});
    }
    for(const [key,attr] of [['titleEn','title'],['labelEn','aria-label']]){
      if(!d[key])continue;
      const original=node.getAttribute(attr);
      labels.push(()=>node.setAttribute(attr,t(original,d[key])));
    }
  }
  const ids=['A','B'];
  let ends,names,pace;
  const kindNames={'发球':'Serve','相持':'Rally','进攻':'Attack','防守':'Defense','失误':'Error','制胜分':'Winner','待定':'Unknown'};
  const kind=s=>en?kindNames[s.kind]||s.kind:s.kind;
  const shortKinds={'进攻':'Atk.','防守':'Def.','制胜分':'Win','待定':'?'};
  const cardKind=s=>en&&cardWidth<84&&shortKinds[s.kind]||kind(s);
  const rallyLabel=n=>en?'Rally '+n:'第 '+n+' 回合';
  const shotCount=n=>en?n+(n===1?' shot':' shots'):n+' 拍';
  const serveSpeed=v=>v?t('发球参考  ','Serve  ')+v+' km/h':t('单机位估算','Single-camera estimate');
  const unknown=()=>t('待确认','Unknown');
  const groups=new Map(), detected=new Map((RALLY.lineups||[]).map(x=>[x.rally,x.near]));
  const groupOf=s=>groups.get(s.rally??1);
  shots.forEach((s,i)=>{
    const id=s.rally??1;
    if(!groups.has(id)){
      const near=RALLY.lineups ? detected.get(id) : groups.size===0?'A':null;
      groups.set(id,{id,first:i,count:0,near});
    }
    groupOf(s).count++;
  });
  const multi=groups.size>1;
  let overrides=state.nearOverrides||{};
  const nearIndex=g=>g?ids.indexOf(overrides[g.id]??g.near):-1;
  // Rows follow people. The renderer always uses s.r and the original court coordinates.
  function rowFor(s){
    const near=nearIndex(groupOf(s));
    return near<0?2:s.r===0?near:1-near;
  }
  const hitter=s=>names[rowFor(s)]??ends[s.r]+' · '+unknown();
  const tones={'发球':'var(--serve)','相持':'var(--rally)','进攻':'var(--drive)','防守':'var(--save)','失误':'#ff8395','制胜分':'#c8ee6e'};
  const pad=v=>String(v).padStart(2,'0');
  const date=t=>{const n=Math.round(t*100);return pad(Math.floor(n/6000))+':'+pad(Math.floor(n/100)%60)+'.'+pad(n%100)};
  const lastKind=shots.at(-1)?.kind;
  function localize(){
    document.documentElement.lang=en?'en':'zh-CN';
    labels.forEach(update=>update());
    ends=en?['Near','Far']:['近端','远端'];
    names=ids.map((id,i)=>{
      const name=RALLY.names?.[i];
      if(!data)return en?ends[i]+' player':ends[i]+'球员';
      if(!name||name===(i?'远端球员':'近端球员')||name==='球员 '+id)return t('球员 ','Player ')+id;
      return name;
    });
    pace=en?{SV:'Serve',FH:'Forehand',BH:'Backhand',VO:'Volley',SM:'Overhead',UN:'Unknown'}:
      {SV:'发球',FH:'正手',BH:'反手',VO:'截击',SM:'高压',UN:'待定'};
    one('pair').replaceChildren(...(data?[names[0],create('em','vs'),names[1]]:[state.name||t('回合分析','Rally Analysis')]));
    one('pair').title=data?names.join(' vs ')+' · '+state.name:state.name;
    one('event').textContent=data?'GPT-6.3 Astra · '+state.name:active?t('本机预览 · 尚未上传','Local preview · Not uploaded'):t('本地回放 · 云端分析','Local replay · Cloud analysis');
    one('event').title=one('event').textContent;
    players.forEach((el,i)=>{el.querySelector('b').textContent=names[i];el.title=names[i]});
    one('source').textContent=data?serveSpeed(RALLY.radar):t('本地播放','Local playback');
    one('info').textContent=data?(multi?groups.size+t(' 个回合  ·  球员归属与分析详情 ›',' rallies  ·  Players & analysis ›'):
      t('球路及速度为估算值  ·  查看分析详情 ›','Estimated paths & speeds  ·  Details ›')):
      active?t('点击「云端分析」选择片段，生成逐拍数据','Choose Analyze to select a clip'):t('导入视频后可选择要分析的回合','Import a video to select a rally');
    if(!audioPeaks.length)one('caption').lastElementChild.textContent=active&&state.hasAudio?t('时间轴','Timeline'):t('无波形','Waveform');
    if(!data)one('tip').textContent=t('⌘O 导入视频　⌘, 设置密钥','⌘O Import　⌘, API Key');
    play.setAttribute('aria-label',movie.paused||movie.ended?t('播放','Play'):t('暂停','Pause'));
    if(!one('warning').hidden)failed();
  }
  localize();
  one('clock').lastElementChild.textContent=date(active?total:0);
  one('info').disabled=!data;
  one('welcome').hidden=active;
  one('analyze').disabled=play.disabled=slider.disabled=!active;
  slider.max=String(total);
  if(active)movie.src=state.src;
  const bars=Array.from({length:16},(_,i)=>{
    const el=document.createElement('i');el.style.height=(30+i*4.6)+'%';one('meter').append(el);return el;
  });
  let current=0,index=-2,beforeFirst=false,raf=0,drag=null;
  let W=0,scale=0,inset=0,cardWidth=70;
  const zoom=one('zoom');
  let zoomed=total>19&&shots.length>0, span=total, origin=0, waveform=null;
  const markerX=t=>inset+scale*(t-origin);
  if(zoomed){
    zoom.hidden=false;
    for(const label of zoom.parentElement.querySelectorAll('span'))label.hidden=true;
    zoom.onclick=()=>{zoomed=!zoomed;relayout()};
  }
  const contacts=shots.map((s,i)=>{
    const b=document.createElement('button'),pin=document.createElement('div');
    b.type='button';b.className='rs-hit';pin.className='rs-stem';pin.setAttribute('aria-hidden','true');
    if(i===shots.length-1)b.dataset.last='';
    track.append(b,pin);
    b.addEventListener('click',()=>jump(s.t));
    return {b,pin};
  });
  function describe(i){
    const s=shots[i],{b,pin}=contacts[i];
    const row=rowFor(s);
    b.dataset.row=pin.dataset.row=row;
    const measured=s.source==='radar';
    const desc=[multi?rallyLabel(groupOf(s).id):'',hitter(s),row<2?ends[s.r]:'',
      s.t.toFixed(2)+t(' 秒',' s'),pace[s.hand],kind(s),
      s.v?(measured?'':t('约 ','≈ '))+s.v+' km/h':t('球速未知','Speed unknown'),
      s.confidence==='low'?t('可信度较低','Low confidence'):'',s.segments.length?'':t('缺少定位数据','Position unavailable')].filter(Boolean).join(' · ');
    b.setAttribute('aria-label',desc);
    b.title=desc+(row===2?t(' · 在分析详情中确认球员',' · Confirm the player in Details'):'');
    const tag=create('span','','rs-tag');
    for(const [cls,x,y] of [['rs-speedline',s.hand,s.v??'–'],['rs-hitinfo',cardKind(s),s.t<60?s.t.toFixed(2):date(s.t).split('.')[0]]]){
      const line=create('span','',cls);
      line.append(create('span',x),create('span',y));tag.append(line);
    }
    b.replaceChildren(tag);
    b.toggleAttribute('data-low',s.confidence==='low');
    b.toggleAttribute('data-long',kind(s).length>2);
    for(const el of [b,pin])el.style.setProperty('--type',tones[s.kind]||'var(--sub)');
  }
  shots.forEach((_,i)=>describe(i));
  let liveSpeed=state.mode==='flight';
  // Instantaneous derivative of the same drag / gravity path as the courts.
  // Normalise each shot at impact; preserve speed loss at the bounce.
  function flightSpeed(segment,time){
    const {start,end,t,until,drag,gravity}=segment;
    const dt=until-t,u=clamp((time-t)/dt),delta=Math.expm1(drag);
    const horizontal=Math.hypot(end[0]-start[0],end[1]-start[1])*delta/(dt*drag*(1+delta*u));
    const vertical=(end[2]-start[2])/dt+gravity*dt*(.5-u);
    return Math.hypot(horizontal,vertical);
  }
  function updateSpeed(s){
    let num=s?.v??0;
    if(liveSpeed&&s?.segments.length&&num){
      const first=s.segments[0];
      const seg=current<first.until?first:s.segments.at(-1);
      num=Math.round(num*flightSpeed(seg,current)/flightSpeed(first,s.t));
      if(!Number.isFinite(num)||num>320||num<0)num=0;
    }
    const display=String(num||'–');
    if(display===speed.textContent)return;
    speed.textContent=display;
    bars.forEach((b,i)=>b.toggleAttribute('data-on',i<Math.round(num/210*bars.length)));
  }
  function select(n,force=false){
    const leading=n<0&&current<shots[0]?.t;
    if(n===index&&leading===beforeFirst&&!force)return;
    beforeFirst=leading;
    index=n;
    const s=shots[n];
    const measured=s?.source==='radar';
    one('note').textContent=!data?t('待分析','No analysis'):!s?(current<shots[0]?.t&&shots[0].hand==='SV'?
      t('等待发球','Pre-serve'):t('等待击球','Between shots')):!s.v?t('无数据','No data'):
      liveSpeed&&s.segments.length?t('飞行估速','In flight'):measured?t('场边测速','Radar'):t('出球估速','Estimated');
    one('readout').title=liveSpeed?
      t('有球路时根据轨迹估算速度，时间轴保留出球速度。','In-flight speed is estimated from the trajectory. The timeline shows speed at impact.'):
      t('仅在画面有明确读数时标注场边测速，其余为估算。','Radar indicates a visible courtside reading. Other speeds are estimates.');
    const group=s?groupOf(s):(leading||!multi?groups.values().next().value:null);
    const near=nearIndex(group);
    if(multi){
      one('count').textContent=s?rallyLabel(group.id)+' · '+(n-group.first+1)+' / '+shotCount(group.count):
        (en?groups.size+' rallies':'共 '+groups.size+' 回合');
      const serve=group&&shots[group.first];
      one('source').textContent=serveSpeed(serve?.hand==='SV'&&serve.source==='radar'?serve.v:null);
    }else{
      one('count').textContent=!data?(active?t('本地预览','Local preview'):t('等待导入','No video')):
        en?(s?'Shot '+(n+1)+' of '+shots.length:shotCount(shots.length)):
        (s?'第 '+(n+1)+' 拍 / ':'')+'共 '+shots.length+' 拍';
    }
    const awaitingServe=leading&&shots[0].hand==='SV';
    one('hitter').textContent=s?hitter(s):awaitingServe?hitter(shots[0]):'';
    one('hitter').title=one('hitter').textContent;
    one('hand').textContent=s?pace[s.hand]:awaitingServe?t('准备发球','Ready to serve'):'';
    one('class').textContent=s&&kind(s)!==pace[s.hand]?kind(s):'';
    one('class').style.setProperty('--type',s?(tones[s.kind]||'var(--sub)'):'inherit');
    const sides=all('side');
    sides[0].title=near>=0?ends[0]+' · '+names[near]:t('近端在左','Near end on the left');
    sides[1].textContent=!multi&&near>=0&&names[near].length<=8?names[near]+t('侧','’s end'):t('近端视角','Near end');
    players.forEach((el,i)=>{
      el.toggleAttribute('data-now',!!s&&rowFor(s)===i);
      el.querySelector('small').textContent=!data?ends[i]:!group?'—':near<0?unknown():ends[i===near?0:1];
    });
    contacts.forEach(({b,pin},i)=>{b.setAttribute('aria-current',i===n?'true':'false');pin.toggleAttribute('data-now',i===n)});
  }
  function drawWave(){
    const sheet=fit(wave);if(!sheet)return;
    const {w,h,g}=sheet,c=getComputedStyle(wave);
    const used=c.color,unused=c.borderTopColor;
    if(!waveform){
      waveform=[];
      const dx=2.85,stride=dx/scale*audioPeaks.length/total;
      let prev=0;
      for(let x=inset;x<W-inset;x+=dx){
        const i=Math.floor((origin+(x-inset)/scale)*audioPeaks.length/total);
        const amp=Math.max(...audioPeaks.slice(i,i+Math.ceil(stride)),0)/99;
        waveform.push([x,Math.max(2,(h-2)*(amp*.86+prev*.14))]);
        prev=amp;
      }
    }
    const now=markerX(current);
    for(const [x,len] of waveform){
      g.fillStyle=x<=now?used:unused;
      g.fillRect(x,(h-len)/2,1.65,len);
    }
  }
  function grid(){
    waveform=null;
    const ticks=one('ticks');ticks.replaceChildren();
    if(!active)return;
    slider.min=String(origin);
    slider.max=String(origin+span);
    zoom.textContent=zoomed?t('全片 ↔','Full ↔'):t('逐拍 ＋','Shots ＋');
    zoom.title=zoomed?t('显示完整时间轴','Show full timeline'):t('放大当前回合','Zoom in on this rally');
    const count=scale>=52?1:scale>=26?2:Math.ceil(60/scale);
    const step=scale>=26?1:count;
    for(let i=Math.ceil(origin*5/step)*step;i<=(origin+span)*5;i+=step){
      const t=i/5,x=markerX(t); if(x<0||x>W)continue;
      const tick=document.createElement('div');tick.className='rs-tick';tick.style.left=x+'px';
      if(i%5===0)tick.dataset.long='';
      if(i%(5*count)===0 && x>=14 && x<W-14) {
        const a=document.createElement('span');a.textContent=Math.floor(t/60)+':'+pad(t%60);tick.append(a);
      }
      ticks.append(tick);
    }
    const prev=[null,null,null];
    contacts.forEach(({b,pin},i)=>{
      const x=markerX(shots[i].t),visible=x>=inset-.1&&x<=W-inset+.1;
      b.hidden=pin.hidden=!visible;
      if(!visible)return;
      const center=clamp(x,cardWidth/2+2,W-cardWidth/2-2);
      b.style.setProperty('--pin',x+'px');
      const r=rowFor(shots[i]),last=prev[r];
      if(r===2){
        pin.hidden=true;
        b.removeAttribute('data-dot');
        b.style.left=x+'px';
        return;
      }
      const dense=!!last && center-last.center<cardWidth;
      if(dense){last.b.setAttribute('data-dot','');last.b.style.left=last.x+'px'}
      b.toggleAttribute('data-dot',dense);
      b.style.left=(dense?x:center)+'px';
      prev[r]={center,x,b};
      pin.style.left=x+'px';

    });

  }
  function relayout(){
    W=track.clientWidth;if(W<10)return;

    const wasCompact=cardWidth<84;
    cardWidth=clamp(Math.floor(W*.088),66,106);
    if(en&&wasCompact!==(cardWidth<84))shots.forEach((_,i)=>describe(i));
    inset=Math.max(18,cardWidth*.31);

    span=zoomed?16:total;
    origin=clamp(current-span/3,0,total-span);
    scale=(W-2*inset)/span;
    track.style.setProperty('--cw',cardWidth+'px');
    delete views[0].dataset.ready;
    grid();refresh(current);
  }
  // Video time is the only playback clock. Never integrate a second timer
  // across pauses, decoder stalls, scrubbing or jumps between strokes.
  let pending=null;
  function refresh(time){
    current=clamp(time,0,total);
    if(zoomed&&W&&!drag&&(current<origin || current>origin+span)){
      origin=clamp(current-span/3,0,total-span);
      grid();
    }
    let i=shots.length-1;
    while(i>=0 && current+.001<shots[i].t)i--;
    if(i>=0){
      const s=shots[i],end=s.segments.at(-1)?.until??s.t+1.5;
      if(current>end+.5 && (i===shots.length-1||shots[i+1].rally!==s.rally||shots[i+1].t-end>1))i=-1;
    }
    select(i);
    updateSpeed(shots[i]);
    stamp.textContent=date(current);
    slider.value=String(current);
    slider.setAttribute('aria-valuetext',current.toFixed(2)+t(' 秒',' s'));
    if(!W)return;
    needle.style.left=clamp(markerX(current),2,W-2)+'px';
    drawWave();
    if(data||!views[0].dataset.ready){views.forEach((v,j)=>court(v,j===1,shots[i],current));views[0].dataset.ready='1'}
  }
  function seek(time){
    pending=clamp(time,0,total);
    if(movie.readyState>=1){
      movie.currentTime=Math.min(offset+pending,movie.duration);
      pending=null;
    }
    refresh(time);
  }
  function jump(time){
    movie.pause();
    seek(time);
  }
  function toggle(){
    if(!active)return;
    if(!movie.paused){movie.pause();return}
    if(movie.ended||current>=total-.008)seek(0);
    movie.play().catch(e=>{if(e.name!=='AbortError')failed()});
  }
  function failed(){
    const alert=one('warning');
    alert.textContent=t('无法播放此视频，请确认原文件仍在本机，或尝试 H.264 编码的 MP4。','Cannot play this video. Check the original file or try an H.264 MP4.');
    alert.hidden=false;
  }
  function frame(){
    if(movie.paused||movie.ended)return;
    if(!drag&&!movie.seeking){
      if(movie.currentTime-offset>=total){movie.pause();refresh(total);return}
      refresh(movie.currentTime-offset);
    }
    raf=requestAnimationFrame(frame);
  }
  function transport(){
    const paused=movie.paused||movie.ended;
    one('start').hidden=!paused;
    one('stop').hidden=paused;
    play.setAttribute('aria-label',paused?t('播放','Play'):t('暂停','Pause'));
    cancelAnimationFrame(raf);
    if(!paused)frame();
    else if(movie.ended)refresh(total);
    else if(!drag&&!movie.seeking)refresh(movie.currentTime-offset);
  }
  movie.addEventListener('play',transport);
  movie.addEventListener('timeupdate',()=>{if(!movie.paused&&movie.currentTime>=offset+total&&offset+total<movie.duration){movie.pause();refresh(total)}});
  movie.addEventListener('pause',transport);
  movie.addEventListener('ended',transport);
  movie.addEventListener('seeked',()=>{if(!drag&&!movie.seeking)refresh(movie.currentTime-offset)});
  movie.addEventListener('loadedmetadata',()=>{if(pending!==null)seek(pending)});
  if(active&&offset>0)seek(0);
  movie.addEventListener('error',failed);
  if(movie.error)failed();
  play.addEventListener('click',toggle);
  function change(clientX){
    const x=clientX-track.getBoundingClientRect().left;
    seek(clamp(origin+(x-inset)/scale,origin,origin+span));
  }
  track.addEventListener('pointerdown',e=>{
    if(!active||e.button!==0||e.target.closest('button')||drag)return;
    e.preventDefault();
    drag={id:e.pointerId,resume:!movie.paused};
    track.setPointerCapture(e.pointerId);
    movie.pause();
    change(e.clientX);
  });
  track.addEventListener('pointermove',e=>{if(drag?.id===e.pointerId)change(e.clientX)});
  function release(e){
    if(drag?.id!==e.pointerId)return;
    const resume=drag.resume;
    drag=null;
    if(resume&&movie.paused&&current<total-.008)toggle();
  }
  for(const type of ['pointerup','pointercancel','lostpointercapture'])track.addEventListener(type,release);
  slider.addEventListener('input',()=>{if(!drag)seek(Number(slider.value))});

  const box=one('box'), heading=box.querySelector('h2');
  let busy=false;
  function panel(name,title){
    movie.pause();
    heading.textContent=title;
    for(const el of box.querySelectorAll('section'))el.hidden=el!==one(name);
    one('close').hidden=busy;
    if(!box.open)box.showModal();
  }
  one('close').onclick=()=>box.close();
  box.oncancel=e=>{if(busy)e.preventDefault()};
  let step='',replays=[];
  function progress(value){
    step=value;
    busy=!!value;
    if(!busy){if(!one('processing').hidden)box.close();return}
    const titles={
      loading:t('正在读取本机视频','Opening video'),
      preparing:t('正在本机准备 MP4 片段','Preparing MP4 clip on this Mac'),
      uploading:t('正在上传所选片段','Uploading the selected clip'),
      analyzing:t('Astra 正在分析画面和原声 · 流式接收','Astra is analyzing video and audio'),
      cleaning:t('正在清理云端文件','Deleting the uploaded file'),
      cancelling:t('正在取消并清理','Canceling and cleaning up')
    };
    panel('processing',titles[step]);
    one('status').textContent=['uploading','analyzing'].includes(step)?
      t('取消会中断本地等待，已产生的 API 用量仍可能计费。','Canceling stops the local wait. API usage already incurred may still be billed.'):t('请稍候…','Please wait…');
    one('cancel').disabled=['cleaning','cancelling'].includes(step);
  }
  one('cancel').onclick=()=>{one('cancel').disabled=true;bridge('cancel')};
  for(const action of ['import','settings','history']){
    one(action).onclick=()=>{movie.pause();bridge(action)};
  }
  one('pick').onclick=one('import').onclick;
  const seconds=s=>{
    const parts=s.trim().split(/[:：]/);
    if(parts.length>3||parts.some((p,i)=>!/^\d+(?:\.\d+)?$/.test(p)||(i>0&&+p>=60)||(i<parts.length-1&&p.includes('.'))))return NaN;
    return parts.reduce((n,p)=>n*60+Number(p),0);
  };
  const fieldTime=t=>pad(Math.floor(Math.round(t*1000)/60000))+':'+(Math.round(t*1000)%60000/1000).toFixed(3).padStart(6,'0');
  const range=()=>{
    const start=seconds(one('from').value);
    let end=seconds(one('to').value);
    if(Math.abs(end-state.duration)<.00051)end=state.duration;
    const valid=start>=0&&end<=state.duration&&end>start;
    one('submit').disabled=!valid;
    one('duration').textContent=valid?t('已选 ','Selected ')+(end-start).toFixed(2)+t(' 秒  /  全片 ',' s  /  Total ')+date(state.duration):
      t('请输入有效的起止时间，结束时间须在全片内。','Choose a valid start and end time within the video.');
    return valid?{start,end}:null;
  };
  function fill(a,b){
    one('from').value=fieldTime(a);
    one('to').value=fieldTime(b);
    range();
  }
  function analyze(){
    if(!active||busy)return;
    panel('choose',t('云端分析','Cloud Analysis'));
    one('filename').textContent=state.name;
    fill(offset,Math.min(state.duration,offset+total));
  }
  one('analyze').onclick=analyze;
  for(const el of box.querySelectorAll('input'))el.oninput=range;
  for(const el of box.querySelectorAll('[data-at]'))el.onclick=()=>{one(el.dataset.at).value=fieldTime(Math.min(state.duration,offset+current));range()};
  one('all').onclick=()=>fill(0,state.duration);
  one('submit').onclick=()=>{const span=range();if(span){box.close();bridge('submit',span)}};
  function history(items){
    replays=items;
    panel('list',t('本次回放','Session Replays'));
    const format=new Intl.DateTimeFormat(en?'en-US':'zh-CN',{dateStyle:'short',timeStyle:'short'});
    const list=one('list');
    list.replaceChildren(create('p',t('仅在本次使用期间保留回放和修改。关闭窗口或退出后清空，原视频不受影响。重新分析会再次计费。','Replays and edits last only for this session. Closing the window or quitting clears them and leaves the original video intact. Analyzing again incurs new charges.')));
    if(!items.length)list.append(create('p',t('本次还没有分析记录。','No replays in this session yet.')));
    for(const item of items){
      const row=create('div','','rs-row'),btn=create('button','','open-row');
      const stamp=item.offset>0?date(item.offset)+' – '+date(item.offset+item.time):date(item.time);
      const active=item.id===state.currentID?t(' · 当前',' · Current'):'';
      btn.append(create('strong',item.name),create('small',[format.format(item.date),stamp,shotCount(item.count)].join('  ·  ')+active+(item.present?'':t(' · 重新定位',' · Locate'))));
      btn.onclick=()=>{box.close();bridge('choose',{id:item.id})};
      row.append(btn);
      const del=create('button',t('移除','Remove'),'del');del.onclick=()=>bridge('delete',{id:item.id});row.append(del);
      list.append(row);
    }
  }
  function lineupList(el){
    if(!state.currentID||!groups.size)return;
    el.append(create('h3',t('球员归属','Player assignments')),create('p',t('上、下轨固定对应两位球员。选择该回合的近端球员即可调整整回合，修改仅在本次回放中有效。问号表示归属待确认。','Each player stays on the same row. Choose the near player for a rally to update all its shots in this replay. A question mark means the player is unknown.')));
    const list=create('div','','rs-lineups');
    for(const g of groups.values()){
      const line=create('div','','rs-lineup'),go=create('button','','rs-jump');
      const title=rallyLabel(g.id);
      go.append(create('strong',title),create('small',date(shots[g.first].t)+' · '+shotCount(g.count)));
      go.title=t('跳到','Go to ')+title;
      go.onclick=()=>{box.close();jump(shots[g.first].t)};
      const label=create('label',ends[0]),pick=document.createElement('select');
      pick.setAttribute('aria-label',title+t('近端球员',' near player'));
      pick.dataset.rally=g.id;
      const auto=names[ids.indexOf(g.near)]??unknown();
      pick.add(new Option(t('自动 · ','Auto · ')+auto,'auto'));
      ids.forEach((id,i)=>pick.add(new Option(names[i],id)));
      pick.add(new Option(unknown(),'unknown'));
      pick.onchange=()=>{
        pick.disabled=true;
        bridge('lineup',{id:state.currentID,rally:g.id,near:pick.value});
      };
      label.append(pick);line.append(go,label);list.append(line);
    }
    el.append(list);
    syncList();
    list.querySelector('[aria-current=true]')?.scrollIntoView({block:'nearest'});
  }
  function syncList(){
    for(const pick of box.querySelectorAll('.rs-lineup select')){
      const g=groups.get(Number(pick.dataset.rally));
      pick.value=overrides[g.id]??'auto';
      pick.disabled=false;
      const line=pick.closest('.rs-lineup');
      line.toggleAttribute('data-unknown',nearIndex(g)<0);
      line.setAttribute('aria-current',String(index>=g.first&&index<g.first+g.count));
    }
  }
  one('info').onclick=()=>{
    panel('summary',t('回合分析','Rally Analysis'));
    const el=one('summary');
    el.replaceChildren(create('p',state.name+' · '+date(offset)+' – '+date(offset+total)));
    if(RALLY.note)el.append(create('p',RALLY.note));
    lineupList(el);
    el.append(create('p',t('GPT-6.3 Astra 按视频估计击球和落点，曲线在本机插值。缺少依据时隐藏球速或球路，金色边框表示可信度较低。','GPT-6.3 Astra estimates contact and bounce points. RallyScope draws the paths locally. Speeds and paths are hidden when evidence is insufficient. A gold border indicates low confidence.')));
    el.append(create('p',t('SV 发球　FH 正手　BH 反手　VO 截击　SM 高压　UN 待定','SV Serve · FH Forehand · BH Backhand · VO Volley · SM Overhead · UN Unknown')));
    el.append(create('p',t('关闭窗口或退出后会清空所有回放及修改，原视频和 API Key 保留。','Closing the window or quitting clears all replays and edits. Your videos and API key are kept.')));
    if(offset>0||total<state.duration-.01){
      const btn=create('button',t('返回完整原片','Back to Full Video'),'rs-original');btn.onclick=()=>{box.close();bridge('original')};el.append(btn);
    }
  };

  function changeLanguage(english){
    if(en===english)return;
    en=english;
    localize();
    shots.forEach((_,i)=>describe(i));
    select(index,true);
    if(W){grid();refresh(current)}
    if(!box.open)return;
    const scroll=box.scrollTop;
    if(busy)progress(step);
    else if(!one('choose').hidden){
      heading.textContent=t('云端分析','Cloud Analysis');
      range(); // Keep both edited time fields.
    }else if(!one('summary').hidden)one('info').onclick();
    else if(!one('list').hidden)history(replays);
    box.scrollTop=scroll;
  }
  function command(key,value){
    if(key==='language'){changeLanguage(value);return}
    if(key==='progress'){progress(value);return}
    if(key==='history'){history(value);return}
    if(key==='pause'){movie.pause();return}
    if(key==='analyze'){analyze();return}
    if(key==='lineups'){
      overrides=value;
      shots.forEach((_,i)=>describe(i));
      syncList();
      grid();
      select(index,true);
      return;
    }
    if(box.open||!active)return;
    if(key==='play')toggle();
    if(key==='back')jump(shots.filter(s=>s.t<current-.025).at(-1)?.t??0);
    if(key==='next')jump(shots.find(s=>s.t>current+.025)?.t??total);
    if(key==='start')jump(0);
    if(key==='end')jump(shots.at(-1)?.t??total);
    if(key==='launch'||key==='flight'){
      liveSpeed=key==='flight';
      select(index,true);
      updateSpeed(shots[index]);
    }
    if(shots.length&&['lost','winner','restore'].includes(key)){
      shots.at(-1).kind=key==='restore'?lastKind:key==='lost'?'失误':'制胜分';
      describe(shots.length-1);
      select(index,true);
    }
  }
  window.rallyCommand=command;
  document.addEventListener('keydown',e=>{
    if(box.open||!active||e.metaKey||e.altKey||e.ctrlKey)return;
    const key=({' ':'play',ArrowLeft:'back',ArrowRight:'next',Home:'start',End:'end'})[e.key];
    if(key){
      e.preventDefault();
      if(key!=='play'||!e.repeat)command(key);
    }
  });
  new ResizeObserver(relayout).observe(document.querySelector('main'));
  relayout();
  if(state.outcome)command(state.outcome);
  if(state.progress)progress(state.progress);
  document.documentElement.dataset.mounted='';
};
