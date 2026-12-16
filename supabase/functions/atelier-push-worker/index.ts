import webpush from "npm:web-push@3.6.7";
import {createClient} from "npm:@supabase/supabase-js@2.49.4";
const db=createClient(Deno.env.get("SUPABASE_URL")!,Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,{auth:{persistSession:false,autoRefreshToken:false}});
const reply=(status:number,obj:unknown)=>new Response(JSON.stringify(obj),{status,headers:{"Content-Type":"application/json","Cache-Control":"no-store"}});
function allowed(endpoint:string){try{const u=new URL(endpoint);return u.protocol==="https:"&&!u.username&&!u.password&&!u.port&&!u.hash&&(u.hostname==="fcm.googleapis.com"||u.hostname==="updates.push.services.mozilla.com"||u.hostname==="web.push.apple.com"||/^[a-z0-9-]+\.notify\.windows\.com$/.test(u.hostname));}catch{return false}}
Deno.serve(async(req)=>{
 if(req.method!=="POST")return reply(405,{error:"method"});
 const token=req.headers.get("x-atelier-worker-token")||"";
 if(!/^[a-f0-9-]{72}$/.test(token))return reply(401,{error:"unauthorized"});
 const candidate=webpush.generateVAPIDKeys();
 const {data,error}=await db.rpc("atelier_push_claim",{p_token:token,p_public:candidate.publicKey,p_private:candidate.privateKey});
 if(error||!data)return reply(403,{error:"claim_denied"});
 const deliveries=Array.isArray(data.deliveries)?data.deliveries:[];
 let sent=0,failed=0;
 await Promise.all(deliveries.map(async(d)=>{
 let result="failed";
 try{
  if(allowed(d.endpoint)){
   const details=webpush.generateRequestDetails({endpoint:d.endpoint,keys:{p256dh:d.p256dh,auth:d.auth}},JSON.stringify({id:d.notification_id,title:d.title,body:d.body}),{vapidDetails:{subject:"https://atelier-mu-three.vercel.app",publicKey:data.publicKey,privateKey:data.privateKey},TTL:86400,urgency:"normal",contentEncoding:"aes128gcm"});
   const headers=new Headers(details.headers as Record<string,string>);headers.delete("content-length");
   const response=await fetch(details.endpoint,{method:"POST",headers,body:details.body,redirect:"error",signal:AbortSignal.timeout(8000)});
   result=response.ok?"sent":[404,410].includes(response.status)?"expired":response.status===429||response.status>=500?"retry":"failed";
   await response.body?.cancel();
  }
 }catch{result="retry";}
 const finish=await db.rpc("atelier_push_finish",{p_token:data.finishToken,p_id:d.id,p_lease:d.lease,p_result:result});
 if(result==="sent"&&!finish.error)sent++;else failed++;
 }));
 return reply(200,{processed:deliveries.length,sent,failed});
});