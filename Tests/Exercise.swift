import AppKit
import WebKit

@MainActor
func exercise(web: WKWebView, window: NSWindow) {
  Task { @MainActor in
    do {
      @MainActor func eval(_ js: String) async throws -> String {
        let output = try await web.callAsyncJavaScript(
          js, arguments: [:], in: nil, contentWorld: .page)
        return output as? String ?? "ok"
      }
      func check(_ condition: Bool, _ msg: String) throws {
        if !condition { throw NSError(domain: msg, code: 1) }
      }
      @MainActor func snapshot(_ key: String) async throws {
        try await Task.sleep(for: .milliseconds(230))
        let shot = try await web.takeSnapshot(configuration: nil)
        let bitmap = NSBitmapImageRep(data: shot.tiffRepresentation!)!
        let url = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent(
          key + ".png")
        try bitmap.representation(using: .png, properties: [:])!.write(to: url)
      }
      let owner = NSApp.delegate as! Coordinator
      let original = URL(fileURLWithPath: CommandLine.arguments[1])
      let testMovie = try await Media.inspect(original)
      try check(testMovie.duration >= 17 && testMovie.hasAudio, "Use a local clip >= 17 seconds with audio")
      try check(owner.session.entries.isEmpty, "session survived launch")
      try await Task.sleep(for:.milliseconds(350))
      let clean = try await eval("return window.RALLY.shots.length===0?'empty':'stale'")
      try check(clean=="empty","launch must only preview the original")
      print("Launch starts without any analysis")
      if CommandLine.arguments.contains("--check-language") {
        try check(InterfaceLanguage.selection == .en, "English choice was lost on relaunch")
        let title = try await eval("return document.querySelector('.rs-import').innerText.trim()")
        try check(title == "Import", "wrong language at startup")
        try await useLanguage(.system)
        let lang = try await eval("return document.documentElement.lang")
        try check(lang == (InterfaceLanguage.english ? "en" : "zh-CN"), "system language")
        print("Persisted language and system reset passed", lang)
        window.performClose(nil)
        return
      }
      if CommandLine.arguments.contains("--launch-only") {
        try await checkAboutPanel()
        window.performClose(nil)
        return
      }
      // Generated timing fixtures exercise playback without baking a particular match into the app.
      var sample = [Shot]()
      for i in 0..<15 {
        let start = 0.5 + Double(i) * 1.14
        let a = Mark(t:start,point:Point(x:1,y:i%2==0 ? 0:23,z:2))
        let b = Mark(t:start+0.5,point:Point(x:-1,y:i%2==0 ? 18:5,z:0.033))
        sample.append(Shot(t:start,hand:i==0 ? "SV":i%2==1 ? "FH":"BH",
          kind:i==0 ? "发球":i==14 ? "失误":"相持", v:i==0 ? 188:110,
          segments:[Segment(a,b)],r:i%2,bounced:true,source:i==0 ? "radar":"estimate",rally:1))
      }
      owner.testTimeline(testMovie,rally:Rally(total:17,shots:sample,peaks:[],radar:188))
      window.setContentSize(NSSize(width: 1280, height: 780))
      try await Task.sleep(for: .milliseconds(1250))
      let state = try await eval(
        """
        const m=document.querySelector('video');
        return JSON.stringify({v:[m.videoWidth,m.videoHeight],error:m.error?.message,loaded:m.readyState,seconds:m.duration,shots:document.querySelectorAll('.rs-hit').length,ui:typeof window.rallyCommand})
        """)
      print("WebKit", state)
      try await snapshot("start")
      try check(
        state.contains("\"shots\":15")
          && state.contains("function"), "movie not ready")
      let assertJS = """
        const m=document.querySelector('video'), play=document.querySelector('.rs-play');
        const wait=ms=>new Promise(resolve=>setTimeout(resolve,ms));
        const assert=(c,txt)=>{if(!c)throw new Error(txt)};
        const key=key=>document.dispatchEvent(new KeyboardEvent('keydown',{key}));
        const shots=[...document.querySelectorAll('.rs-hit')];
        const el=k=>document.querySelector('.rs-'+k);
        const settle=async()=>{for(let j=0;j<50&&m.seeking;j++)await wait(25);await wait(40);assert(!m.seeking,'seek timed out')};
        const checkSize=()=>{
          const r=el('tape').getBoundingClientRect();
          assert(r.bottom<=innerHeight && document.body.scrollWidth<=innerWidth,'timeline outside window '+r.bottom+' / '+innerHeight);
          for(let i=0;i<shots.length;i++){
            const hit=shots[i],bb=hit.getBoundingClientRect();
            assert(bb.width>50,'hidden shot '+i);
            if(i>1)assert(shots[i-2].getBoundingClientRect().right<=bb.left,'overlapping shots '+i);
            for(let item of hit.querySelectorAll('.rs-speedline,.rs-hitinfo'))
              assert(item.scrollWidth<=item.clientWidth+1,'overflow '+i+': '+item.innerText+' '+item.scrollWidth+' / '+item.clientWidth);
          }
          return innerWidth+'x'+innerHeight;
        };
        """
      print(
        try await eval(
          assertJS + """
            m.muted=true;
            window.rallyCommand('launch');
            assert(shots.length===15,'missing shot markers');
            play.click();await wait(1050);
            assert(!m.paused&&m.currentTime>.55,'play failed at '+m.currentTime+' err '+m.error?.message);
            key(' ');await wait(100);
            assert(m.paused,'pause failed');
            shots[0].click();await settle();
            assert(el('current').innerText==='188','radar failed at first serve');
            const time=m.currentTime;
            await wait(180);assert(m.currentTime===time,'pause drift');
            for(let [i,h] of shots.entries()){
              h.click();await settle();
              const s=RALLY.shots[i];
              assert(Math.abs(m.currentTime-s.t)<.01 && h.getAttribute('aria-current')==='true','shot '+i+' at '+m.currentTime+' vs '+s.t);
              assert(el('current').innerText===String(s.v),'speed '+i);
            }
            assert(el('class').innerText==='失误'&&shots.at(-1).innerText.includes('失误'),'result incorrect');
            key('ArrowLeft');await settle();assert(el('hand').innerText==='正手','previous');
            key('ArrowRight');await settle();assert(el('class').innerText==='失误','next');
            return 'All shots, launch speed, keyboard and playback OK at '+checkSize();
            """))
      try await snapshot("last")
      let menu = NSApp.mainMenu!.items.first { $0.title == "回放" }!.submenu!.items.last!.submenu!
      menu.performActionForItem(at: 1)
      try await Task.sleep(for: .milliseconds(200))
      print(
        try await eval(
          assertJS + """
            assert(el('class').innerText==='制胜分'&&shots.at(-1).innerText.includes('制胜分'),'winner missing');
            return 'Winner and error menu '+checkSize();
            """))
      menu.performActionForItem(at: 0)
      try await Task.sleep(for: .milliseconds(120))
      print(
        try await eval(
          assertJS + """
            assert(el('class').innerText==='失误','error missing');
            play.click();await wait(1000);assert(m.currentTime>=16.98&&m.paused,'end');
            play.click();await wait(330);assert(m.currentTime>0 && m.currentTime<3,'restart');play.click();
            m.currentTime=5.61;await settle();
            const canvas=el('court'),ctx=canvas.getContext('2d');
            const pixels=ctx.getImageData(0,0,canvas.width,canvas.height).data;
            assert(pixels.some((v,i)=>i%4===1&&v>240),'court not drawn');
            return 'Replay and trajectory OK at '+m.currentTime;
            """))
      try await snapshot("rally")
      window.setContentSize(NSSize(width: 910, height: 610))
      try await Task.sleep(for: .milliseconds(280))
      menu.performActionForItem(at: 1)
      try await Task.sleep(for: .milliseconds(210))
      try await snapshot("small")
      print(try await eval(assertJS + "return 'Minimum window '+checkSize()"))
      try await useLanguage(.en)
      print(try await eval(assertJS + """
        assert(el('class').innerText==='Winner' && m.currentTime>16,'lost outcome or position');
        assert(el('hand').innerText==='Backhand' && el('import').innerText.trim()==='Import','labels');
        assert(el('player').querySelector('b').textContent==='Player A','fallback');
        assert(!/[一-龥]/.test(document.body.innerText),'Chinese in English UI: '+document.body.innerText);
        for(let el of document.querySelectorAll('[title],[aria-label]')){
          assert(!/[一-龥]/.test((el.title||'')+(el.getAttribute('aria-label')||'')),'untranslated '+el.outerHTML.slice(0,120));
        }
        for(const key of ['top','transport','foot','info','title','readout']){
          assert(el(key).scrollWidth<=el(key).clientWidth+1,key+' overflow');
        }
        return 'English at minimum window '+checkSize();
        """))
      try await snapshot("english-small")
      _ = try await eval(assertJS + """
        shots[4].click(); await settle(); await m.play(); window.beforeSwitch=m.currentTime;
        """)
      try await useLanguage(.zh)
      print(try await eval(assertJS + """
        assert(!m.paused&&m.currentTime>window.beforeSwitch&&m.currentTime<window.beforeSwitch+2,'playback interrupted');
        m.pause(); shots.at(-1).click(); await settle();
        return 'Language switch during live playback passed';
        """))
      menu.performActionForItem(at: 0)
      try await Task.sleep(for: .milliseconds(200))
      let speedMenu = NSApp.mainMenu!.items.first { $0.title == "回放" }!.submenu!.items.first {
        $0.title == "球速显示"
      }!.submenu!
      speedMenu.performActionForItem(at: 1)
      print(
        try await eval(
          assertJS + """
              m.currentTime=.60;await settle();
              const early=Number(el('current').textContent);
              m.currentTime=.98;await settle();
              const late=Number(el('current').textContent);
              assert(early<188&&early>late&&late>0,'flight speed '+early+' '+late);
              assert(shots[0].innerText.includes('188'),'radar text');
              return 'Flight mode speed during serve '+early+' → '+late;
            """))
      speedMenu.performActionForItem(at: 0)
      print(
        try await eval(
          assertJS + """
              window.rallyCommand('start');await settle();
              m.muted=true;
              const times=new Set();let drift=0,count=0;
              const observer=new MutationObserver(()=>{
                for (const [i,hit] of shots.entries()) if(hit.getAttribute('aria-current')==='true')times.add(i);
              });
              observer.observe(el('track'),{subtree:true,attributes:true,attributeFilter:['aria-current']});
              await m.play();
              const begin=performance.now();
              while(!m.paused && performance.now()-begin<23500){
                await wait(45);
                const actual=Number(el('slider').value),sec=m.currentTime;
                drift=Math.max(drift,Math.abs(actual-sec));count++;
                const i=shots.findIndex(b=>b.getAttribute('aria-current')==='true');
                if(i>=0){
                  times.add(i);
                  assert(el('current').textContent===String(RALLY.shots[i].v),'wrong speed '+i);
                  assert(actual>=RALLY.shots[i].t-.003&&actual<=(RALLY.shots[i+1]?.t??18)+.003,'wrong shot '+i);
                }
              }
              observer.disconnect();
              assert(m.paused&&m.currentTime>=16.98&&times.size===15&&drift<.20,'continuous playback '+[...times]+' max drift '+drift+' at '+m.currentTime+' paused '+m.paused+' samples '+count+' elapsed '+(performance.now()-begin));
              return 'Continuous playback OK, '+times.size+' shots, '+count+' samples, max video/indicator drift '+drift.toFixed(3)+' s';
            """))
      let parent = Bundle.main.bundleURL.deletingLastPathComponent()
      let temp = parent.appending(path: UUID().uuidString)
      try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
      defer { try? FileManager.default.removeItem(at: temp) }
      let selected = temp.appending(path: "移动录像 & # 训练."+original.pathExtension)
      try FileManager.default.copyItem(at: original, to: selected)
      @MainActor func waitFor(_ state: String) async throws {
        for _ in 0..<160 {
          try await Task.sleep(for: .milliseconds(150))
          if let got = try? await eval("return (window.RALLY && (" + state + ")) ? 'yes':'no'"),
            got == "yes"
          {
            return
          }
        }
        throw NSError(domain: "Timeout " + state, code: 1)
      }
      owner.application(NSApp, open: [selected])
      try await waitFor("RALLY.shots.length===0 && document.querySelector('video').readyState>=2")
      print(
        try await eval(
          assertJS + """
            assert(el('pair').textContent.includes('移动录像'),'path encoding');
            assert(!el('analyze').disabled,'analyze button disabled');
            el('analyze').click();
            assert(el('box').open && !el('submit').disabled,'open analysis dialog');
            el('from').value='99999';el('from').dispatchEvent(new Event('input'));
            assert(el('submit').disabled,'invalid range');
            el('from').value='00:01.000';el('to').value='5.25';el('from').dispatchEvent(new Event('input'));
            assert(!el('submit').disabled && el('duration').innerText.includes('4.25'),'range seconds');
            return 'Import, preview, selection and input checks passed';
            """))
      try await snapshot("range")
      try await useLanguage(.en)
      _ = try await eval(assertJS + """
        assert(el('box').open&&el('from').value==='00:01.000'&&el('to').value==='5.25','range lost');
        assert(el('consent').innerText.includes('API charges')&&el('submit').innerText==='Upload & Analyze','English consent');
        assert(!el('submit').disabled&&el('duration').innerText.includes('4.25'),'range disabled');
        """)
      try await snapshot("english-range")
      try await useLanguage(.zh)
      _ = try await eval("document.querySelector('.rs-submit').click()")
      try await waitFor("RALLY.shots.length===3 && document.querySelector('video').readyState>=2")
      let entries = owner.session.entries
      guard let entry = entries.first else { throw Problem("Missing history") }
      try check(
        entry.url == selected && entry.rally.offset == 1 && entry.rally.total == 4.25,
        "saved selection")
      print(
        try await eval(
          assertJS + """
            await settle();
            assert(Math.abs(m.currentTime-1)<.03,'initial offset '+m.currentTime);
            assert(RALLY.peaks.length>100,'no waveform');
            assert(shots.map(x=>x.dataset.row).join('')==='101','fixed rows for B, A, B');
            assert(RALLY.shots.map(x=>x.r).join('')==='100','physical ends for far, near, near');
            assert(el('pair').textContent==='林越vs陈澄' && shots[2].title.includes('陈澄'),'stable pair');
            assert(RALLY.shots[0].segments.length===2 && RALLY.shots[2].segments.length===0,'missing segments');
            shots[0].click();await settle();assert(Math.abs(m.currentTime-1.15)<.02,'seek offset');
            assert(el('current').textContent==='119','cloud speed');
            const labels=()=>[...document.querySelectorAll('.rs-player')].map(x=>x.textContent).join('/');
            assert(labels()==='林越近端/陈澄远端'&&el('hitter').textContent==='陈澄','first rally right names');
            shots[2].click();await settle();assert(el('current').textContent==='–','no speed fallback');
            assert(labels()==='林越远端/陈澄近端'&&el('hitter').textContent==='陈澄','changed ends');
            assert(el('count').textContent.includes('第 2 回合')&&document.querySelectorAll('.rs-player')[1].hasAttribute('data-now'),'second rally');
            assert(document.querySelectorAll('.rs-side')[1].textContent==='近端视角','camera remains fixed');
            key('ArrowLeft');await settle();
            assert(labels()==='林越近端/陈澄远端'&&el('hitter').textContent==='林越','backward across change');
            key('ArrowRight');await settle();
            assert(labels()==='林越远端/陈澄近端'&&el('hitter').textContent==='陈澄','forward across change');
            el('info').click();assert(el('summary').textContent.includes('<img')&&!el('summary').querySelector('img'),'unsafe text');
            el('close').click();
            m.muted=true;play.click();await wait(1100);
            assert(m.paused&&Math.abs(m.currentTime-5.25)<.2,'clip end '+m.currentTime);
            play.click();await wait(200);m.pause();
            assert(m.currentTime>=1 && m.currentTime<1.6,'clip replay '+m.currentTime);
            el('history').click();return 'Simulated Astra, playback offsets, gaps and replay passed';
            """))
      try await waitFor(
        "document.querySelector('.rs-box').open && document.querySelector('.open-row')")
      try await snapshot("history")
      try await useLanguage(.en)
      _ = try await eval(assertJS + """
        assert(el('box').open && el('heading').innerText.includes('Session Replays'),'history title');
        assert(document.querySelector('.open-row small').innerText.includes('3 shots'),'history count');
        assert(document.querySelector('.del').innerText==='Remove','delete label');
        """)
      try await useLanguage(.zh)
      _ = try await eval(
        "document.querySelector('.rs-close').click();document.querySelector('.rs-info').click();document.querySelector('.rs-original').click()"
      )
      try await waitFor("RALLY.shots.length===0 && document.querySelector('video').readyState>=2")
      _ = try await eval("document.querySelector('.rs-history').click()")
      try await waitFor("document.querySelector('.open-row')")
      _ = try await eval("document.querySelector('.open-row').click()")
      try await waitFor("RALLY.shots.length===3 && document.querySelector('video').readyState>=2")
      let adjust = """
        const update=async value=>{
          const choice=document.querySelector('select[data-rally="2"]');
          choice.value=value;
          choice.dispatchEvent(new Event('change'));
          for(let i=0;i<60&&choice.disabled;i++)await wait(20);
          assert(!choice.disabled && choice.value===value,'saved near '+value);
        };
        """
      print(try await eval(assertJS + adjust + """
        shots[2].click();await settle();
        assert(el('hitter').textContent==='陈澄','stored mapping');
        el('info').click();
        await update('unknown');
        assert(shots[2].dataset.row==='2' && el('hitter').textContent.includes('待确认'),'unknown in neutral row');
        assert(!document.querySelector('.rs-player[data-now]'),'no false attribution');
        assert(shots[2].getBoundingClientRect().width===20,'visible question mark');
        await update('A');
        assert(shots.map(x=>x.dataset.row).join('')==='100','manual adjustment of rally 2');
        assert(el('hitter').textContent==='林越' && shots[2].title.includes('林越'),'corrected hitter + tooltip');
        assert(Math.abs(m.currentTime-4.50)<.02,'adjustment changed time');
        return 'Reopened mapping, unassigned state, local adjustment and position preserved';
        """))
      try await snapshot("lineups")
      try await useLanguage(.en)
      _ = try await eval(assertJS + """
        assert(el('summary').innerText.includes('Player assignments')&&el('hitter').textContent==='林越','identity');
        assert(document.querySelector('select[data-rally="2"]').value==='A','override after switching');
        assert(el('count').innerText.includes('Rally 2') && Math.abs(m.currentTime-4.50)<.02,'rally time');
        assert(!el('summary').querySelector('img')&&el('summary').innerText.includes('<img'),'original note');
        """)
      try await snapshot("english-details")
      try await useLanguage(.zh)
      try check(owner.session.entries.first?.nearOverrides == ["2": "A"], "override not saved")
      _ = try await eval("document.querySelector('.rs-close').click();document.querySelector('.rs-history').click()")
      try await waitFor("document.querySelector('.open-row')")
      _ = try await eval("document.querySelector('.open-row').click()")
      try await waitFor("document.querySelector('select[data-rally]')===null && RALLY.shots.length===3 && document.querySelector('video').readyState>=2")
      print(try await eval(assertJS + adjust + """
        assert(shots[2].dataset.row==='0','persistent correction');
        el('info').click();await update('auto');
        assert(shots[2].dataset.row==='1','auto restore');
        document.querySelectorAll('.rs-jump')[1].click();await settle();
        assert(!el('box').open && el('hitter').textContent==='陈澄','jump to second rally');
        return 'Saved correction, restore and rally navigation passed';
        """))
      try await snapshot("swapped")
      try check(owner.session.entries.first?.nearOverrides == nil, "auto restore failed")
      owner.session.remove(entry)
      try check(owner.session.entries.isEmpty, "removal")
      // Same ends, swapped ends, unclear identities, then a confirmed pair again.
      let schedule = ["A", "A", "B", nil, "A"].enumerated().map {
        Lineup(rally: $0.offset + 1, near: $0.element)
      }
      var series = [Shot]()
      for i in 0..<10 {
        series.append(Shot(
          t: Double(i) * 1.5 + 0.3, hand: i % 2 == 0 ? "SV" : "FH",
          kind: i % 2 == 0 ? "发球" : "相持", v: nil, segments: [], r: i % 2, rally: i / 2 + 1))
      }
      owner.testTimeline(testMovie, rally: Rally(
        total: 17, shots: series, peaks: [], names: ["球员 A", "球员 B"], lineups: schedule))
      try await waitFor("RALLY.shots.length===10 && document.querySelector('video').readyState>=2")
      print(try await eval(assertJS + """
        assert(shots.map(b=>b.dataset.row).join('')==='0101102201','two-sided changes and unknown rally');
        assert(shots[5].title.includes('球员 A · 远端'),'far side returns on A row');
        for(const i of [7,8,4,5,6,1,9]){
          shots[i].click();await settle();
          const row='0101102201'[i];
          const active=document.querySelector('.rs-player[data-now]');
          if(row==='2')assert(!active&&el('hitter').textContent.includes('待确认'),'unknown restored');
          else assert(active.querySelector('b').textContent==='球员 '+(row==='0'?'A':'B'),'wrong player '+i);
        }
        m.currentTime=16.5;await settle();
        assert(el('hitter').textContent==='','gap');
        window.rallyCommand('start');await settle();
        assert(el('hitter').textContent==='球员 A','first serve after seeking across gaps');
        return 'Five-rally identity and seek checks passed';
        """))
      owner.testTimeline(testMovie, rally: Rally(
        total: 17, shots: Array(series.prefix(4)), peaks: [], names: ["旧甲","旧乙"]))
      try await waitFor("RALLY.shots.length===4")
      print(try await eval(assertJS + """
        assert(shots.map(b=>b.dataset.row).join('')==='0122','unverified legacy rally');
        return 'Legacy multi-rally fallback passed';
        """))
      var longShots = [Shot]()
      for i in 0..<70 {
        longShots.append(
          Shot(t: Double(i) + 0.2, hand: "FH", kind: "相持", v: 110, segments: [], r: i % 2))
      }
      owner.testTimeline(testMovie, rally: Rally(total: 71, shots: longShots, peaks: []))
      try await waitFor("RALLY.shots.length===70")
      print(
        try await eval(
          assertJS + """
            assert(!el('zoom').hidden && shots.filter(s=>!s.hidden).length===16,'detail window');
            el('zoom').click();
            assert(shots.every(s=>!s.hidden) && el('slider').max==='71','full timeline');
            el('zoom').click();
            assert(shots[69].hidden,'detail restored');
            return 'Long timeline zoom passed';
            """))
      owner.testEmpty()
      try await waitFor(
        "!document.querySelector('.rs-welcome').hidden && document.querySelector('.rs-analyze').disabled"
      )
      try await snapshot("welcome")
      try await useLanguage(.en)
      _ = try await eval(assertJS + """
        assert(document.querySelector('h1').innerText==='Import a tennis video','welcome');
        assert(!/[一-龥]/.test(document.body.innerText),'untranslated welcome');
        for(let phase of ['loading','preparing','uploading','analyzing','cleaning','cancelling']){
          window.rallyCommand('progress',phase);
          assert(el('cancel').disabled===['cleaning','cancelling'].includes(phase),'cancel state');
          assert(!/[一-龥]/.test(el('box').innerText),'untranslated progress');
        }
        window.rallyCommand('progress','');
        """)
      try await snapshot("english-welcome")
      try await useLanguage(.zh)
      print("Offline history, deletion and standalone welcome checks passed")
      try FileManager.default.removeItem(at: temp)
      owner.session.save(entry)
      try check(owner.session.entries.count==1, "one item left before closing")
      print("Integration checks passed. Closing the last window with an in-memory result.")
      window.performClose(nil)
    } catch {
      print("FAILED", error, (error as NSError).userInfo)
      exit(1)
    }
  }
}

@MainActor
private func useLanguage(_ language: InterfaceLanguage) async throws {
  func languageMenu() -> NSMenu? {
    NSApp.mainMenu?.items.first?.submenu?.item(withTitle: "语言 / Language")?.submenu
  }
  guard let menu = languageMenu(),
    let i = menu.items.firstIndex(where: { $0.representedObject as? String == language.rawValue })
  else { throw Problem("Language menu missing") }
  menu.performActionForItem(at: i)
  try await Task.sleep(for: .milliseconds(160))
  guard languageMenu()?.items[i].state == .on, InterfaceLanguage.selection == language,
    NSApp.mainMenu?.item(withTitle: InterfaceLanguage.english ? "Playback" : "回放") != nil
  else { throw Problem("Language did not apply to native menus") }
}

@MainActor
private func checkAboutPanel() async throws {
  func descendants(_ view: NSView) -> [NSView] {
    [view] + view.subviews.flatMap { descendants($0) }
  }
  guard let menu = NSApp.mainMenu?.items.first?.submenu,
    let index = menu.items.firstIndex(where: { $0.title == "关于 RallyScope" })
  else { throw Problem("About menu missing") }
  menu.performActionForItem(at: index)
  try await Task.sleep(for: .milliseconds(350))
  guard let panel = NSApp.windows.compactMap({ $0 as? AboutPanel }).first, panel.isVisible,
    let root = panel.contentView
  else { throw Problem("About panel did not open") }
  let views = descendants(root)
  guard let languages = views.compactMap({ $0 as? NSSegmentedControl }).first,
    let body = views.compactMap({ $0 as? NSTextView }).first(where: { !$0.isFieldEditor }),
    let file = Bundle.main.url(forResource: "LICENSE", withExtension: "txt"),
    let copyright = Bundle.main.object(forInfoDictionaryKey: "NSHumanReadableCopyright") as? String,
    copyright.contains("© 2026 Severus Chu"),
    views.compactMap({ $0 as? NSTextField }).contains(where: { $0.stringValue == copyright }),
    languages.selectedSegment == 0, !body.isEditable, body.isSelectable
  else { throw Problem("About panel missing license controls or copyright") }
  let license = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n---\n")
  guard license.count == 3, license[0].contains(copyright),
    license[1].contains("闭源软件"), license[1].contains("个人非商业"), license[1].contains("书面授权"),
    license[2].contains("closed-source"), license[2].contains("personal, non-commercial"),
    license[2].contains("prior written authorization")
  else { throw Problem("License incomplete") }
  for i in [0, 1, 0] {
    if languages.selectedSegment != i {
      languages.selectedSegment = i
      languages.sendAction(languages.action, to: languages.target)
    }
    try await Task.sleep(for: .milliseconds(160))
    guard body.string.trimmingCharacters(in: .whitespacesAndNewlines)
      == license[i + 1].trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(
        of: "\n\n", with: "\n"),
      body.visibleRect.minY < 1, body.visibleRect.height > 200, body.visibleRect.width > 350,
      let image = root.bitmapImageRepForCachingDisplay(in: root.bounds)
    else { throw Problem("License text or layout failed for segment \(i), \(body.visibleRect)") }
    root.cacheDisplay(in: root.bounds, to: image)
    // The native panel draws its background behind the content view.
    if let context = NSGraphicsContext(bitmapImageRep: image)?.cgContext {
      context.setBlendMode(.destinationOver)
      context.setFillColor(panel.backgroundColor.cgColor)
      context.fill(CGRect(x: 0, y: 0, width: image.pixelsWide, height: image.pixelsHigh))
    }
    let output = Bundle.main.bundleURL.deletingLastPathComponent()
      .appendingPathComponent("about-\(i).png")
    try image.representation(using: .png, properties: [:])!.write(to: output)
    body.scrollToEndOfDocument(nil)
  }
  panel.performClose(nil)
  guard !panel.isVisible else { throw Problem("About panel stayed open") }
  menu.performActionForItem(at: index)
  guard panel.isVisible else { throw Problem("About panel did not reopen") }
  try await useLanguage(.en)
  guard panel.title == "About RallyScope", languages.selectedSegment == 1,
    body.string.contains("closed-source") else { throw Problem("About language did not follow UI") }
  print("About menu, copyright, both license texts, language switching, close and reopen passed")
}
