'use strict';
self.addEventListener('install',()=>self.skipWaiting());
self.addEventListener('activate',event=>event.waitUntil(self.clients.claim()));
self.addEventListener('push',event=>{
 let p={};try{p=event.data?.json()||{}}catch{}
 let title=typeof p.title==='string'?p.title.slice(0,100):'Atelier';
 let body=typeof p.body==='string'?p.body.slice(0,220):'Une nouvelle activité vous attend.';
 let tag=typeof p.id==='string'&&/^[0-9a-f-]{36}$/i.test(p.id)?p.id:'atelier-activity';
 event.waitUntil(self.registration.showNotification(title,{body,tag,icon:'/atelier-icon.svg',badge:'/atelier-icon.svg',data:{url:'/?notifications=1'}}));
});
self.addEventListener('notificationclick',event=>{
 event.notification.close();
 event.waitUntil((async()=>{
  let clients=await self.clients.matchAll({type:'window',includeUncontrolled:true});
  for(let client of clients){if(new URL(client.url).origin===self.location.origin){await client.focus();client.postMessage({type:'ATELIER_NOTIFICATIONS'});return}}
  await self.clients.openWindow('/?notifications=1');
 })());
});