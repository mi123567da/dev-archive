from pathlib import Path
path=Path('./AI/PolyStrata/chat-lora/index.html')
s=Path('./AI/PolyStrata/chat-web/index.html').read_text(encoding='utf-8')
s=s.replace('Qwen4-35B-A3B 本地对话','Qwen4 · 本地创作').replace('高 · 默认','高').replace('value="high" selected','value="high"').replace('value="off"','value="off" selected')
s=s.replace('</style>',"""
    .options { display:flex; align-items:center; gap:16px; flex-wrap:wrap; padding:10px 16px; border-bottom:1px solid var(--border); font-size:14px; }
    .options label { display:flex; align-items:center; gap:6px; }
    input[type=checkbox]{ width:16px; height:16px; accent-color:var(--accent); margin:0; }
    #active {color:var(--muted);font-size:12px;margin-left:auto}
    [hidden]{display:none!important}
    #statebar { padding:9px 16px; color:var(--warn); font-size:14px; background:var(--panel-2) }
    button:disabled,select:disabled {opacity:.55;cursor:wait}
    @media(max-width:650px){.options{gap:10px}#active{margin:0;width:100%}.controls{gap:5px}.controls button,select{padding:5px 7px}.composer-hint{flex-wrap:wrap}.app{height:100dvh}}
  </style>""")
s=s.replace('<a class="btn-link" href="http://127.0.0.1:8080/" target="_blank" rel="noopener">监控面板</a>','<button id="exit" type="button" title="关闭本地创作服务并释放显存">退出服务</button>')
s=s.replace('</header>',"""</header>
    <section class="options" aria-label="创作设置">
      <label>文风 <select id="style"><option value="rp">角色创作 · V5</option><option value="zh">自然中文 · ZhStyle</option><option value="plain">原版文风</option></select></label>
      <label title="单独调整拒答倾向"><input id="heretic" type="checkbox" checked>低拒答 · Heretic</label>
      <span id="active" aria-live="polite"></span>
    </section>
    <div id="statebar" role="status"><span id="detail">正在连接本地服务…</span> <button id="retry" hidden>重新加载</button></div>""")
s=s.replace('本地模型已接入 PolyStrata','今天想写点什么？').replace('直接输入内容开始对话。关闭思考模式会更快，高/极高思考模式适合推理和写代码。','文风切换从下一条消息生效。想让模型忘记上一段剧情，点「新对话」。')
s=s.replace('模型：qwen4-35b-a3b-apex-i-compact（上下文 128K）','Qwen4 35B · 本地运行 · 16K 上下文').replace('接口：http://127.0.0.1:8080/v1','闲置 10 分钟后释放显存')
s=s.replace('let messages = [];',"""const stylePick = document.getElementById('style'), heretic = document.getElementById('heretic');
    const exitBtn = document.getElementById('exit'), bar = document.getElementById('statebar'), retry = document.getElementById('retry');
    const detail = document.getElementById('detail');
    let stopped=false, canSend=false;
    function updateSettings() {
      const style = stylePick.value;
      document.getElementById('active').textContent = [style==='rp'?'V5 × 0.35':style==='zh'?'ZhStyle × 1':'',heretic.checked?'Heretic × 1':''].filter(Boolean).join('  +  ') || '全部扩展已关闭';
      localStorage.setItem('q4-prefs',JSON.stringify([style,heretic.checked,effortSelect.value]));
    }
    try {
      const [style,h,e] = JSON.parse(localStorage.getItem('q4-prefs'));
      if(['rp','zh','plain'].includes(style))stylePick.value=style;
      heretic.checked=!!h;
      if(['off','low','high','xhigh'].includes(e))effortSelect.value=e;
    } catch {}
    for (const el of [stylePick,heretic,effortSelect])el.addEventListener('change',updateSettings);
    updateSettings();
    let messages = [];""")
s=s.replace('function setGenerating(busy) {', '''function setGenerating(busy) {
      for(const el of [stylePick,heretic,effortSelect,exitBtn])el.disabled=busy;
      sendBtn.disabled=!busy && !canSend;''')
s=s.replace('const text = promptInput.value.trim();','if(!canSend || stopped)return;\n      const text = promptInput.value.trim();')
s=s.replace('model: MODEL_ID,','model: MODEL_ID, style:stylePick.value, heretic:heretic.checked, effort,')
s=s.replace('view.metaDiv.textContent = parts.join','parts.push(document.getElementById("active").textContent);\n        view.metaDiv.textContent = parts.join')
s=s[:s.index('    async function refreshHealth()')] + """
    const post = path=>fetch(path,{method:'POST',headers:{'Content-Type':'application/json'},body:'{}'});
    async function refreshHealth() {
      if(stopped)return;
      let state;
      try {state=(await (await fetch('/api/health',{cache:'no-store'})).json()).state}
      catch {state='服务未连接，请重新双击启动器。'}
      if(stopped)return;
      const ready=state==='ready', idle=state==='idle', loading=state==='loading';
      canSend=ready||idle;
      if(!activeController)sendBtn.disabled=!canSend;
      healthPill.dataset.state=ready?'ready':(idle||loading)?'checking':'offline';
      healthText.textContent=ready?'已就绪':idle?'已休眠':loading?'加载中':'未连接';
      bar.hidden=ready;
      detail.textContent=idle?'发送消息会自动唤醒模型。':loading?'正在加载模型和扩展，首次启动可能需要几分钟。':state;
      retry.hidden=ready||loading;
      if(!activeController)exitBtn.disabled=loading;
    }
    retry.onclick=async()=>{retry.hidden=true;await post('/wake');setTimeout(refreshHealth,300)};
    exitBtn.onclick=async()=>{
      if(!confirm('退出会释放显存，所有打开的创作页面都会断开。确定退出？'))return;
      const response=await post('/exit');
      if(!response.ok){alert('请等生成或加载结束后再退出。');return}
      stopped=true;canSend=false;sendBtn.disabled=true;exitBtn.disabled=true;retry.hidden=true;
      bar.hidden=false;detail.textContent='已退出。再次使用请双击一键启动器。';
      healthText.textContent='已退出';healthPill.dataset.state='offline';
    };
    sendBtn.disabled=true;
""" + s[s.index('    sendBtn.addEventListener("click"'):]
s=s.replace('refreshHealth, 5000','refreshHealth, 2000')
path.write_text(s,encoding='utf8')

