/* קצפת: the link between index.html (customer), branch.html (branch) and the orders server.
   Fill in both lines after supabase/schema.sql was run. Empty = no server, no requests, the pages work as a demo.
   After any change here, change the ?v= of live.js in both pages: browsers keep the old file for some minutes.
   key is the publishable key only. A secret key must never be here: this file is public. */
(()=>{'use strict';
const CONFIG={
  url:'https://cdriqwndvbhrqbdrpbfa.supabase.co',
  key:'sb_publishable_SDrqR0bNa9lEBjm3FiQ4iQ_xs9YjuKn',  /* publishable */
  /* how customers log in. google = the button. mail = password, link and code by email: true only after an SMTP server was set in Supabase */
  google:true,mail:false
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
/* bearer = the login of a customer. Only Live.account.call gives one, all the other calls stay anonymous */
const call=async(fn,args,bearer)=>{
  if(!on)throw fail('offline');
  const stop=new AbortController(),t=setTimeout(()=>stop.abort(),WAIT);let r,d;
  try{
    r=await fetch(URL_+'/rest/v1/rpc/'+fn,{method:'POST',headers:{apikey:KEY,'Content-Type':'application/json',...(bearer?{Authorization:'Bearer '+bearer}:{})},body:JSON.stringify(args),signal:stop.signal,cache:'no-store',credentials:'omit',referrerPolicy:'no-referrer'});
    d=await r.text();
  }catch(e){throw fail('offline')}finally{clearTimeout(t)}
  if(bearer&&r.status===401)throw fail('jwt');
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

/* ---------- the customer's account: Supabase Auth, straight over its REST API. An option only, no order needs it ----------
   A password goes to Supabase Auth and nowhere else: it is not kept and not logged. The login of this device is in kz-account
   {access, refresh, expiresAt, id, email}, and everything else of the account has a key that starts with kz-account too, so that logging out removes it all.
   kz-account-ask {email, kind, at} = the last email this device asked for: a link of any other login is confirmed by the customer first */
const AK='kz-account',MAILWAIT=20000,ASKED=864e5,hearers=new Set();
let mem=null,noStore=false,seenId=null,chain=Promise.resolve();
const lsGet=k=>{try{return JSON.parse(localStorage.getItem(k))}catch(e){return null}};
const lsSet=(k,v)=>{try{if(v==null)localStorage.removeItem(k);else localStorage.setItem(k,JSON.stringify(v));return true}catch(e){return false}};
const str=x=>typeof x==='string'&&x!=='';
const sess=()=>{const s=noStore?mem:lsGet(AK);return s&&str(s.access)&&str(s.refresh)&&str(s.id)&&str(s.email)?s:null};
const wipe=()=>{try{Object.keys(localStorage).filter(k=>k.startsWith(AK)).forEach(k=>localStorage.removeItem(k))}catch(e){/* no storage */}};
const person=()=>{const s=on?sess():null;return s?{id:s.id,email:s.email}:null};
/* why: in, out, expired, or other = another tab did it */
const announce=why=>{const u=person(),k=u&&u.id;if(k===seenId)return;seenId=k;hearers.forEach(f=>{try{f(u,why)}catch(e){console.error(e)}})};
const keep=(s,why)=>{const was=sess();if(!s||!was||was.id!==s.id)wipe();mem=s;if(s)noStore=!lsSet(AK,s);else noStore=false;announce(why)};
/* what the server gave for a login. The user comes from the server and never from a link */
const sessOf=(d,u=d&&d.user)=>{if(!d||!str(d.access_token)||!str(d.refresh_token)||!u||!str(u.id)||!str(u.email))throw fail('server');
  return{access:d.access_token,refresh:d.refresh_token,expiresAt:Date.now()+Math.min(604800,Math.max(30,+d.expires_in||3600))*1000,id:u.id,email:u.email}};
/* login = wrong email or password, confirm = the email was not confirmed yet, weak, invalid, email = not an address, exists, code = wrong, used or expired code or link,
   mails = too many emails, limit = too many tries, mail = the email could not be sent, off, missing = no accounts here, ended = this login is over */
const WHY={invalid_credentials:'login',user_banned:'login',email_not_confirmed:'confirm',weak_password:'weak',email_address_invalid:'email',user_already_exists:'exists',email_exists:'exists',otp_expired:'code',
  over_email_send_rate_limit:'mails',over_request_rate_limit:'limit',email_address_not_authorized:'mail',signup_disabled:'off',email_provider_disabled:'off',otp_disabled:'off',captcha_failed:'off',same_password:'same',
  bad_code_verifier:'code',flow_state_not_found:'code',flow_state_expired:'code',
  bad_jwt:'ended',no_authorization:'ended',session_not_found:'ended',session_expired:'ended',user_not_found:'ended',refresh_token_not_found:'ended',refresh_token_already_used:'ended'};
const auth=async(path,body,{method='POST',bearer,mail}={})=>{
  if(!on)throw fail('missing');
  const stop=new AbortController(),t=setTimeout(()=>stop.abort(),mail?MAILWAIT:WAIT);let r,d;
  try{
    r=await fetch(URL_+'/auth/v1/'+path,{method,headers:{apikey:KEY,...(body?{'Content-Type':'application/json'}:{}),...(bearer?{Authorization:'Bearer '+bearer}:{})},body:body?JSON.stringify(body):undefined,signal:stop.signal,cache:'no-store',credentials:'omit',referrerPolicy:'no-referrer'});
    d=await r.text();
  }catch(e){throw fail('offline')}finally{clearTimeout(t)}
  try{d=d?JSON.parse(d):{}}catch(e){d=null}
  if(r.ok){if(d&&typeof d==='object')return d;throw fail('server')}
  const c=d&&(d.error_code||d.error);
  throw fail(Object.hasOwn(WHY,c)?WHY[c]:r.status===429?'limit':r.status>=500?mail?'mail':'server':d&&c?'invalid':r.status===404?'missing':'server')};
/* one tab at a time. A tab that was frozen while it held the lock does not stop the others for ever */
const alone=f=>{if(!navigator.locks){const p=chain.then(f);chain=p.catch(()=>{});return p}
  const stop=new AbortController(),t=setTimeout(()=>stop.abort(),WAIT+5000);let ran=false;
  return navigator.locks.request(AK,{signal:stop.signal},()=>{ran=true;clearTimeout(t);return f()}).catch(e=>{clearTimeout(t);if(ran)throw e;return f()})};
const leaveServer=async s=>{try{await auth('logout?scope=local',null,{bearer:s.access})}catch(e){if(e.code!=='ended')return;
  try{const d=await auth('token?grant_type=refresh_token',{refresh_token:s.refresh});await auth('logout?scope=local',null,{bearer:d.access_token})}catch(x){/* over already, or no network */}}};
/* orders on their way to the account: kz-mine [{uid, token, again, at}]. They wait here until the server has them, also when the login ran out or the page
   was closed, and only that customer sends them. The key does not start with kz-account, so that another login does not remove them. Logging out does */
const QK='kz-mine',QMAX=60*864e5;let queue=null,sending=null,retry=0,tried=0;
const waiting=()=>{const q=queue||lsGet(QK);return Array.isArray(q)?q.filter(x=>x&&str(x.uid)&&str(x.token)&&x.at>Date.now()-QMAX):[]};
const wait=q=>{q=q.slice(-30);queue=lsSet(QK,q.length?q:null)?null:q};
const flush=()=>{clearTimeout(retry);return sending=sending||(async()=>{let left=false;const done=new Set();
  for(;;){const u=person(),x=u&&waiting().find(x=>x.uid===u.id&&!done.has(x.token));if(!x)break;done.add(x.token);
    try{await account.call('kz_my_add',{p:{token:x.token,again:x.again||null}},x.uid)}
    catch(e){if(['offline','server','limit','missing','auth'].includes(e.code)){left=e.code!=='missing'&&e.code!=='auth';break}/* refused for good: another account has it, or there is no such order */}
    wait(waiting().filter(y=>y.token!==x.token||y.uid!==x.uid))}
  if(!left)tried=0;else if(tried<5)retry=setTimeout(flush,15000*2**tried++)})().finally(()=>{sending=null})};
/* a new access token in place of the old one. No network: the login stays. Refused: the login is over, unless another tab renewed it meanwhile */
const renew=old=>alone(async()=>{const s=sess();if(!s)throw fail('auth');if(s.access!==old)return s;let d;
  try{d=await auth('token?grant_type=refresh_token',{refresh_token:s.refresh})}
  catch(e){if(e.code!=='ended'&&e.code!=='invalid')throw e;
    await new Promise(r=>setTimeout(r,400));const n=sess();if(n&&n.refresh!==s.refresh)return n;
    if(n)keep(null,'expired');throw fail('auth')}
  const n=sessOf(d),c=sess();
  /* logged out while it was on its way. A renewal of another tab is the same login, so nothing is ended then */
  if(!c||c.id!==s.id){leaveServer(n);throw fail('auth')}
  if(c.refresh!==s.refresh)return c;
  keep(n,'in');return n});
const fresh=async uid=>{let s=sess();if(!s||(uid&&s.id!==uid))throw fail('auth');if(s.expiresAt-Date.now()<60000)s=await renew(s.access);if(uid&&s.id!==uid)throw fail('auth');return s};
const enter=(d,u)=>{const s=sessOf(d,u),was=sess();if(was&&was.id!==s.id)leaveServer(was);keep(s,'in');lsSet(AK+'-ask',null);return person()};
const home=()=>'redirect_to='+encodeURIComponent(location.origin+location.pathname),mailOf=e=>String(e).trim().toLowerCase();
const asked=(email,kind)=>lsSet(AK+'-ask',{email,kind,at:Date.now()});
const post=async(path,body,kind)=>{const email=body.email;await auth(path+'?'+home(),body,{mail:true});asked(email,kind);return{mail:true}};
const pending=()=>{const a=lsGet(AK+'-ask');return a&&str(a.email)&&['up','link','new'].includes(a.kind)&&Math.abs(Date.now()-a.at)<ASKED?{email:a.email,kind:a.kind,at:a.at}:null};
/* Google: the page leaves for Google and comes back with a code, which is worth nothing without the verifier that stays on this device (PKCE).
   So a stranger's link can not log a customer in to another account */
const b64=a=>btoa(String.fromCharCode(...new Uint8Array(a))).replace(/\+/g,'-').replace(/\//g,'_').replace(/=+$/,'');
const account={
  ways:{google:!!cfg.google,mail:!!cfg.mail},
  /* gives the address to go to, or the error off when Google is not set in Supabase */
  google:async()=>{const d=await auth('settings',null,{method:'GET'});if(!d.external||!d.external.google)throw fail('off');
    const v=b64(crypto.getRandomValues(new Uint8Array(48))),c=b64(await crypto.subtle.digest('SHA-256',new TextEncoder().encode(v)));
    if(!lsSet(AK+'-google',{v,at:Date.now()}))throw fail('off');
    return URL_+'/auth/v1/authorize?provider=google&'+home()+'&code_challenge='+c+'&code_challenge_method=s256'},
  dropGoogle:()=>{lsSet(AK+'-google',null)},
  /* the code that came back. The verifier is used once */
  back:async code=>{const g=lsGet(AK+'-google');lsSet(AK+'-google',null);if(!g||!str(g.v)||!(Math.abs(Date.now()-g.at)<36e5))throw fail('code');
    return enter(await auth('token?grant_type=pkce',{auth_code:String(code),code_verifier:g.v}))},
  user:person, /* {id, email} or null, at once and without a request */
  pending, /* the last email this device asked for, {email, kind: up, link or new, at}, or null */
  forget:()=>{lsSet(AK+'-ask',null)},
  on:fn=>{hearers.add(fn);return()=>hearers.delete(fn)}, /* fn(user or null, why) after every login and logout, also of another tab */
  /* {in: true}, or {mail: true} = an email has to be opened first. An address that has an account already gets the same answer, or a login when the password is right */
  signUp:async(email,password)=>{email=mailOf(email);let d;
    try{d=await auth('signup?'+home(),{email,password},{mail:true})}
    catch(e){if(e.code!=='exists')throw e;try{return await account.signIn(email,password)}catch(x){if(x.code!=='login'&&x.code!=='confirm')throw x;return{mail:true}}}
    if(d.access_token){enter(d);return{in:true}}asked(email,'up');return{mail:true}},
  signIn:async(email,password)=>{enter(await auth('token?grant_type=password',{email:mailOf(email),password}));return{in:true}},
  sendLink:email=>post('otp',{email:mailOf(email),create_user:true},'link'),
  sendAgain:email=>post('resend',{type:'signup',email:mailOf(email)},'up'),
  sendForgot:email=>post('recover',{email:mailOf(email)},'new'),
  /* the code of the email. kind as in pending */
  code:async(email,code,kind)=>enter(await auth('verify',{type:kind==='new'?'recovery':'email',email:mailOf(email),token:String(code)})),
  setPassword:async password=>{let s=await fresh();const go=()=>auth('user',{password},{method:'PUT',bearer:s.access});
    try{await go()}catch(e){if(e.code==='same')return;if(e.code!=='ended')throw e;s=await renew(s.access);await go()}},
  /* the answer of an email link, as the page took it out of its address: {access_token, refresh_token, expires_in, type}.
     Gives {email, kind, sure, accept, refuse}. sure = this device asked for it. Nothing is kept before accept() */
  land:async h=>{let u;try{u=await auth('user',null,{method:'GET',bearer:String(h.access_token)})}catch(e){throw e.code==='ended'||e.code==='invalid'?fail('code'):e}
    const d={access_token:h.access_token,refresh_token:h.refresh_token,expires_in:h.expires_in};sessOf(d,u);
    const a=pending(),me=person();
    return{email:u.email,kind:h.type==='recovery'?'new':h.type==='signup'?'up':'link',sure:!!(a&&a.email===mailOf(u.email)||me&&me.id===u.id),accept:()=>enter(d,u),refuse:()=>{leaveServer({access:h.access_token,refresh:h.refresh_token})}}},
  /* at the start of the page: renews a login that is about to run out, else no request */
  check:()=>fresh().then(person),
  /* this device only. It is out at once, also without a network */
  signOut:()=>{const s=sess();if(s)wait(waiting().filter(x=>x.uid!==s.id));keep(null,'out');if(s)leaveServer(s)},
  /* what the server keeps for this customer. uid = user().id, so that an answer never reaches another one */
  me:uid=>account.call('kz_me',{},uid), /* {branch or null, orders: how many} */
  setBranch:(uid,branch)=>account.call('kz_me_set',{p:{branch}},uid),
  orders:(uid,o={})=>account.call('kz_my_orders',{p:o},uid), /* {orders: [{key, branch, number, at, total, items, again, status}], more}. o = {before: key, limit} */
  /* an order that was received joins the account. Never fails: it is kept on the device and sent again until the server has it, once */
  add:o=>{wait([...waiting().filter(x=>x.token!==o.token),{uid:o.uid,token:o.token,again:o.again||null,at:Date.now()}]);tried=0;return(sending||Promise.resolve()).then(flush)},
  flush,
  /* a kz_me or kz_my function as this customer. uid = only as this one: another customer who logged in meanwhile is the error 'auth', as is no login */
  call:async(fn,args,uid)=>{if(!/^kz_(me|my)(_|$)/.test(fn))throw fail('invalid');const s=await fresh(uid);
    try{return await call(fn,args,s.access)}catch(e){if(e.code!=='jwt')throw e}
    const n=await renew(s.access);if(n.id!==s.id)throw fail('auth');
    try{return await call(fn,args,n.access)}catch(e){throw e.code==='jwt'?fail('server'):e}}
};
seenId=on?(person()||{}).id||null:null;
addEventListener('storage',e=>{if(e.key===AK||e.key===null)announce('other')});
addEventListener('pageshow',()=>announce('other'));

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
  account,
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
  shiftDay:(m,day)=>call('kz_shift_day',{p_token:tok(m),p_day:day||null}),
  /* a sale at the counter by the staff: p = {requestId, items} -> {key, total, at}. voidSale takes it back, up to 10 minutes later */
  sale:(s,p)=>call('kz_sale',{p_token:tok(s),p}),
  voidSale:(s,key)=>call('kz_sale_void',{p_token:tok(s),p_key:String(key)}),
  /* {today, week}: sales from the site and at the counter, each with prev, the same stretch a week earlier. A server without it is the error 'missing' */
  shiftSum:m=>call('kz_shift_sum',{p_token:tok(m)})
};
})();
