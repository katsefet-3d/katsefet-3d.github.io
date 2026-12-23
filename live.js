/* קצפת: the link between index.html (customer), branch.html (branch) and the orders server.
   Fill in both lines after supabase/schema.sql was run. Empty = no server, no requests, the pages work as a demo.
   After any change here, change the ?v= of live.js in both pages: browsers keep the old file for some minutes.
   key is the publishable key only. A secret key must never be here: this file is public. */
(()=>{'use strict';
const CONFIG={
  url:'https://cdriqwndvbhrqbdrpbfa.supabase.co',
  key:'sb_publishable_SDrqR0bNa9lEBjm3FiQ4iQ_xs9YjuKn'  /* publishable */
};
const cfg={...CONFIG,...window.KATSEFET_LIVE},URL_=String(cfg.url||'').trim().replace(/\/+$/,''),KEY=String(cfg.key||'').trim();
const secret=k=>{if(/^sb_secret_/.test(k))return true;try{return JSON.parse(atob(k.split('.')[1].replace(/-/g,'+').replace(/_/g,'/'))).role==='service_role'}catch(e){return false}};
let on=/^https?:\/\/\S+$/.test(URL_)&&!!KEY;
if(on&&secret(KEY)){on=false;console.error('live.js: this is a secret key. Only the publishable key may be here.')}

/* with +-10%: a customer page reads its branch at least every 30 seconds also while the socket is up */
const POLL=12000,CALM=27000,GAP=500,WAIT=10000,BEAT=20000;
const fail=(code,field,count)=>{const e=new Error('live: '+code+(field?' '+field:''));e.code=code;if(field)e.field=field;if(count!=null)e.count=count;return e};
let skew=0;

/* ---------- requests ---------- */
const call=async(fn,args)=>{
  if(!on)throw fail('offline');
  const stop=new AbortController(),t=setTimeout(()=>stop.abort(),WAIT);let r,d;
  try{
    r=await fetch(URL_+'/rest/v1/rpc/'+fn,{method:'POST',headers:{apikey:KEY,'Content-Type':'application/json'},body:JSON.stringify(args),signal:stop.signal,cache:'no-store',credentials:'omit',referrerPolicy:'no-referrer'});
    d=await r.text();
  }catch(e){throw fail('offline')}finally{clearTimeout(t)}
  if(!r.ok)throw fail(r.status===429?'limit':r.status===404?'missing':r.status===400||r.status===413?'invalid':'server');
  try{d=JSON.parse(d)}catch(e){throw fail('server')}
  if(!d||typeof d!=='object')throw fail('server');
  if(d.error)throw fail(d.error,d.field,d.count);
  if(d.now){skew=d.now-Date.now();delete d.now}
  return d};

/* ---------- one socket for all the topics of the page ---------- */
const topics=new Map(); /* topic -> {subs:Set of {signal,link}, ref, up, wait, tries, retry} */
let ws=null,ref=0,beat=0,beatRef=null,tries=0,again=0,shut=0;
const next=()=>String(++ref),delay=n=>Math.min(15000,1000*2**n)*(.7+Math.random()*.6);
const put=(topic,event,payload,r,join)=>{if(ws&&ws.readyState===1)ws.send(JSON.stringify({topic,event,payload,ref:r,join_ref:join}))};
const link=(t,up)=>{if(t.up===up)return;t.up=up;[...t.subs].forEach(s=>s.link(up))};
const join=(name,t)=>{clearTimeout(t.retry);clearTimeout(t.wait);t.ref=next();
  put('realtime:'+name,'phx_join',{config:{broadcast:{ack:false,self:false},presence:{enabled:false,key:''},postgres_changes:[],private:false}},t.ref,t.ref);
  t.wait=setTimeout(()=>rejoin(name,t),WAIT)};
const rejoin=(name,t)=>{clearTimeout(t.wait);clearTimeout(t.retry);link(t,false);if(topics.get(name)===t)t.retry=setTimeout(()=>{if(topics.get(name)===t&&ws&&ws.readyState===1)join(name,t)},delay(t.tries++))};
const down=()=>{if(ws){const s=ws;ws=null;s.onopen=s.onmessage=s.onclose=s.onerror=null;try{s.close()}catch(e){/* already closed */}}
  clearInterval(beat);clearTimeout(again);again=0;beatRef=null;
  topics.forEach(t=>{clearTimeout(t.wait);clearTimeout(t.retry);link(t,false)});
  if(topics.size)again=setTimeout(connect,delay(tries++))};
const connect=()=>{clearTimeout(again);again=0;if(ws||!topics.size)return;
  let s;try{s=new WebSocket(URL_.replace(/^http/,'ws')+'/realtime/v1/websocket?apikey='+encodeURIComponent(KEY)+'&vsn=1.0.0')}catch(e){return down()}
  ws=s;const late=setTimeout(()=>{if(ws===s&&s.readyState!==1)down()},WAIT);
  s.onclose=s.onerror=()=>{clearTimeout(late);if(ws===s)down()};
  s.onopen=()=>{clearTimeout(late);topics.forEach((t,n)=>join(n,t));
    beat=setInterval(()=>{if(beatRef)return down();beatRef=next();put('phoenix','heartbeat',{},beatRef)},BEAT)};
  s.onmessage=e=>{let m;try{m=JSON.parse(e.data)}catch(x){return}
    if(m.topic==='phoenix'){if(m.ref===beatRef)beatRef=null;return}
    const name=String(m.topic).slice(9),t=topics.get(name);if(!t)return;
    if(m.event==='broadcast')return[...t.subs].forEach(x=>x.signal());
    if(m.event==='phx_reply'&&m.ref===t.ref){clearTimeout(t.wait);if(m.payload&&m.payload.status==='ok'){tries=t.tries=0;link(t,true)}else rejoin(name,t)}
    else if((m.event==='phx_error'||m.event==='phx_close')&&(!m.join_ref||m.join_ref===t.ref))rejoin(name,t)}};
const listen=(name,sub)=>{let t=topics.get(name);clearTimeout(shut);
  if(!t){topics.set(name,t={subs:new Set(),ref:null,up:false,wait:0,tries:0,retry:0});if(ws&&ws.readyState===1)join(name,t)}
  t.subs.add(sub);if(t.up)sub.link(true);if(!again)connect();
  return()=>{if(!t.subs.delete(sub)||t.subs.size||topics.get(name)!==t)return;
    clearTimeout(t.wait);clearTimeout(t.retry);topics.delete(name);put('realtime:'+name,'phx_leave',{},next(),t.ref);
    if(!topics.size)shut=setTimeout(()=>{if(!topics.size){tries=0;down()}},0)}};
/* the network is back or the page is seen again: do not wait for the backoff */
const wake=()=>{if(again){tries=0;connect()}watchers.forEach(w=>w.wake())};
const watchers=new Set();
const seen=()=>{if(!document.hidden)wake()};
const hear=y=>{const f=y?'addEventListener':'removeEventListener';window[f]('online',wake);window[f]('pageshow',wake);document[f]('visibilitychange',seen)};

/* Reads, then reads again on a signal, on a timer and when the link returns. Signals can be forged, so they
   carry nothing and reads are at least GAP apart. Never two reads at once: an old answer cannot pass a new one.
   read() -> {data, topic}; data undefined = unchanged */
const watch=(read,fn,onLink,{calm=POLL,idle=false,spread=0,end=[]}={})=>{
  if(!on)return()=>{};
  let dead=false,busy=false,dirty=false,timer=0,soon=0,at=-1e9,up=false,ok=null,last,topic=null,leave=null,said=null;
  const tell=()=>{const s=ok===null?null:!ok?'offline':up?'live':'poll';if(s&&s!==said&&!dead){said=s;if(onLink)give(onLink,s)}};
  const give=(f,x)=>{try{f(x)}catch(e){console.error(e)}};
  const plan=()=>{clearTimeout(timer);if(!dead)timer=setTimeout(()=>{if(idle&&document.hidden)plan();else go()},(up&&ok?calm:POLL)*(.9+Math.random()*.2))};
  const ask=(extra=0)=>{if(dead)return;if(busy){dirty=true;return}if(soon)return;soon=setTimeout(()=>{soon=0;go()},Math.max(0,at+GAP-performance.now())+extra)};
  const sub={signal:()=>ask(Math.random()*spread),link:v=>{up=v;tell();if(v)ask();else plan()}};
  const go=async()=>{if(dead)return;if(busy){dirty=true;return}busy=true;clearTimeout(timer);clearTimeout(soon);soon=0;at=performance.now();
    let r=null,err=null;try{r=await read()}catch(e){err=e}
    busy=false;if(dead)return;
    if(err&&end.includes(err.code)){stop();give(fn,null);return}
    ok=!err;
    if(r){if(r.topic&&r.topic!==topic){if(leave)leave();topic=r.topic;leave=listen(topic,sub)}
      if(r.data!==undefined){const j=JSON.stringify(r.data);if(j!==last){last=j;give(fn,r.data)}}}
    if(dead)return;tell();plan();if(dirty){dirty=false;ask()}};
  const stop=()=>{if(dead)return;dead=true;clearTimeout(timer);clearTimeout(soon);watchers.delete(me);if(!watchers.size)hear(false);if(leave)leave()};
  const me={wake:()=>ask()};
  if(!watchers.size)hear(true);watchers.add(me);go();return stop};

/* ---------- the API of the pages ---------- */
const tok=s=>String(s&&s.token||s||'');
const id=()=>[...crypto.getRandomValues(new Uint8Array(16))].map(b=>b.toString(16).padStart(2,'0')).join('');
/* soldOut is always a list here: null = nothing was counted yet, so nothing ran out. With null the customer page would show its
   example of flavours that ran out, and the first item that the branch marks would bring them back */
const branch=async b=>{if(!on)return null;try{const i=await call('kz_branch',{p_branch:String(b)});return{...i,soldOut:Array.isArray(i.soldOut)?i.soldOut:[]}}catch(e){if(e.code==='notfound')return null;throw e}};
const readOrder=async t=>{const{topic,...data}=await call('kz_order',{p_token:tok(t)});return{data,topic}};
const readBoard=async(s,rev)=>{const{topic,rev:r,same,...data}=await call('kz_board',{p_token:tok(s),p_rev:rev||null});return same?{same}:{data,topic,rev:r}};
const readStock=async(m,rev)=>{const{topic,rev:r,same,...data}=await call('kz_stock',{p_token:tok(m),p_rev:rev||null});return same?{same}:{data,topic,rev:r}};
/* a server without the shift tools yet: says so, and asks it again only once in a minute */
const readShift=async(m,rev)=>{if(m.none&&performance.now()-m.none<60000)return{data:{missing:true}};
  try{const{topic,rev:r,same,...data}=await call('kz_shift',{p_token:tok(m),p_rev:rev||null});m.none=0;return same?{same}:{data,topic,rev:r}}
  catch(e){if(e.code!=='missing')throw e;m.none=performance.now();return{data:{missing:true}}}};
/* reads by rev: an unchanged answer is a few bytes */
const byRev=(read,s,fn,onLink)=>{let rev=null;return watch(async()=>{const r=await read(s,rev);if(r.rev)rev=r.rev;return r},fn,onLink,{end:['auth']})};

window.Live={
  on,
  /* a new request id: make one per order and keep it for every retry of that order */
  id,
  /* the server's clock, for waits and delays on a device whose clock is wrong */
  now:()=>Date.now()+(Math.abs(skew)>2000?skew:0),
  branch,
  watchBranch:(b,fn,onLink)=>watch(async()=>({data:await branch(b),topic:'kz-branch-'+b}),fn,onLink,{calm:CALM,idle:true,spread:400}),
  send:o=>call('kz_send',{p:{branch:o.branch,name:o.name,phone:o.phone,items:o.items,note:o.note||'',requestId:o.requestId||id()}}),
  order:async t=>(await readOrder(t)).data,
  watchOrder:(t,fn,onLink)=>watch(()=>readOrder(t),fn,onLink,{end:['notfound']}), /* fn(null), once, when there is no such order */
  login:(b,code)=>call('kz_login',{p_branch:String(b),p_code:String(code)}),
  logout:async s=>{await call('kz_logout',{p_token:tok(s)})},
  board:async s=>(await readBoard(s)).data,
  watchBoard:(s,fn,onLink)=>byRev(readBoard,s,fn,onLink), /* fn(null), once, when the login ended */
  setStatus:(s,key,status)=>call('kz_status',{p_token:tok(s),p_key:String(key),p_status:status}),
  /* load numbers, and open or busy. Only a manager opens and closes (setOpen): across that line it is the error 'manager' and nothing is saved */
  setBranch:(s,o)=>call('kz_set',{p_token:tok(s),p:o}),
  /* stock, for the shift manager. s = the staff login, m = what stockLogin gave: keep it in memory only.
     A wrong code is the error 'auth' with the field 'code', 'auth' without a field = the staff login ended */
  stockLogin:(s,code,name)=>call('kz_stock_login',{p_token:tok(s),p_code:String(code),p_name:String(name)}),
  stockLogout:async m=>{await call('kz_stock_logout',{p_token:tok(m)})},
  watchStock:(m,fn,onLink)=>byRev(readStock,m,fn,onLink), /* {items, name}. fn(null), once, when the manager's login ended */
  /* keep the requestId for every retry of the same changes: they are applied once */
  setStock:(m,o)=>call('kz_stock_set',{p_token:tok(m),p:{requestId:o.requestId||id(),kind:o.kind||'update',changes:o.changes}}),
  addStock:(m,o)=>call('kz_stock_add',{p_token:tok(m),p:{...o,requestId:o.requestId||id()}}),
  stockDay:(m,day)=>call('kz_stock_day',{p_token:tok(m),p_day:day||null}),
  /* the shift tools, with the same login. {day, name, tasks, workers, check, handover, open, seq}, or {missing:true}. Of two answers the one with the
     higher seq is newer. fn(null), once, when the login ended */
  watchShift:(m,fn,onLink)=>{const t={token:tok(m),none:0};return byRev(readShift,t,fn,onLink)},
  setTask:(m,o)=>call('kz_shift_task',{p_token:tok(m),p:{...o,requestId:o.requestId||id()}}), /* {action, id, ...} as in kz_shift_task */
  setCheck:(m,o)=>call('kz_shift_check',{p_token:tok(m),p:{requestId:o.requestId||id(),id:o.id,done:!!o.done,day:o.day}}),
  /* opens (true) or closes the branch for orders, gives {open: {open, state, by, at}, seq, repeat}. The error 'orders' with count = orders are still
     on the board and nothing was closed: ask, then send again with sure. Keep the requestId for every retry */
  setOpen:(m,o)=>call('kz_shift_open',{p_token:tok(m),p:{requestId:o.requestId||id(),open:o.open,...(o.sure?{sure:true}:{})}}),
  /* keep the requestId of a handover until it was saved: the same one is written once */
  writeHand:(m,o)=>call('kz_shift_hand',{p_token:tok(m),p:{requestId:o.requestId||id(),action:'write',note:String(o.note||''),shift:o.shift||null}}),
  readHand:(m,o)=>call('kz_shift_hand',{p_token:tok(m),p:{requestId:o.requestId||id(),action:'read',id:String(o.id)}}),
  /* the summary of a working day, 04:00 to 04:00. null = the running one */
  shiftDay:(m,day)=>call('kz_shift_day',{p_token:tok(m),p_day:day||null})
};
})();
