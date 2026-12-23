/* The customer page's "ready for pickup" notification, and nothing else: no fetch handler and no cache, so no page is ever served from here.
   index.html registers it, and shows the notification itself. Here is only the tap on it */
self.addEventListener('install',()=>self.skipWaiting());
self.addEventListener('notificationclick',e=>{const n=e.notification,home=new URL('./',self.location.href);n.close();
  e.waitUntil((async()=>{
    /* only the customer page: branch.html is on the same site */
    const all=await self.clients.matchAll({type:'window',includeUncontrolled:true}),mine=all.filter(c=>[home.pathname,home.pathname+'index.html'].includes(new URL(c.url).pathname));
    let c=mine.find(c=>c.visibilityState==='visible')||mine[0];
    if(c)try{c=await c.focus()}catch(x){c=null}
    if(!c)c=await self.clients.openWindow(home.href);
    if(c)c.postMessage({ready:n.data})})())});
