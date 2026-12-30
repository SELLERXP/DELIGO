// Local Node 24+ mocked Edge tests, no network, keys, or database.
const assert = require('node:assert/strict');
const { stripTypeScriptTypes } = require('node:module');
const { readFileSync } = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const file=path.join(__dirname,'../functions/smooth-service/index.ts');
const code=stripTypeScriptTypes(readFileSync(file,'utf8').replace(/^import .*;\s*$/m,''));
let handler, routes=0, rows=[], authorized=true;
function createClient(url,key){
  if(key==='public')return {auth:{getUser:async()=>authorized?{data:{user:{id:'rider',email_confirmed_at:'now'}}}:{error:true}}};
  return {
    rpc:async()=>({data:true}),
    from(table){
      const filters={};let insert=null;let head=false;
      const query={
        select(columns,options){head=options?.head===true;return query;},
        eq(k,v){filters[k]=v;return query;},
        limit:async()=>head?{error:null}:{error:true},
        maybeSingle:async()=>({data:table==='ride_test_access'?{rider_id:'rider'}:rows.find(r=>Object.entries(filters).every(([k,v])=>r[k]===v))??null}),
        insert(data){insert=data;return query;},
        single:async()=>{
          const r={...insert,id:'row-'+(rows.length+1),created_at:'2026-12-21T00:00:00Z',
            fare_dzd:insert.service_kind==='parcel'?450+({small:0,medium:100,large:200})[insert.parcel_size]:500};
          rows.push(r);return {data:r};
        },
      };
      return query;
    }
  };
}
vm.runInNewContext(code,{createClient, Deno:{serve:f=>handler=f,env:{get:k=>({
  SUPABASE_URL:'https://example.test',SUPABASE_ANON_KEY:'public',SUPABASE_SERVICE_ROLE_KEY:'server',GEOAPIFY_ROUTING_KEY:'fake'
})[k]}}, Response,URL,URLSearchParams,AbortSignal,fetch:async()=>{routes++;return new Response(JSON.stringify({features:[{properties:{distance:10000,time:600}}]}));}});
const call=async(data, token='x.y.z')=>{
 const r=await handler(new Request('https://example.test',{method:'POST',headers:{Authorization:'Bearer '+token},body:JSON.stringify(data)}));
 return {status:r.status,data:await r.json()};
};
const ride={client_request_id:'11111111-1111-4111-8111-111111111111',pickup_lat:36.75,pickup_lon:3.05,destination_lat:36.76,destination_lon:3.06};
const parcel={...ride,client_request_id:'22222222-2222-4222-8222-222222222222',service_kind:'parcel',parcel_size:'medium',recipient_alias:'Demo',recipient_demo_phone:'0000000001',fare_dzd:1};
(async()=>{
 assert.equal((await call({action:'parcel_capability'},'bad')).status,401);
 assert.equal((await call({action:'parcel_capability'})).data.parcel_enabled,true);
 assert.equal(routes,0);
 assert.equal((await call({...parcel,recipient_demo_phone:'0555555555'})).status,400);
 assert.equal((await call({...parcel,parcel_size:'unknown'})).status,400);
 assert.equal((await call({...ride,parcel_size:'medium'})).status,400);
 assert.equal(routes,0);
 const a=await call(ride);assert.equal(a.status,201);assert.equal(a.data.ride.service_kind,'ride');
 const b=await call(parcel);assert.equal(b.status,201);assert.equal(b.data.ride.fare_dzd,550);
 assert.equal(b.data.ride.service_kind,'parcel');assert.equal(b.data.ride.recipient_alias,undefined);
 assert.equal((await call(parcel)).status,200);assert.equal(routes,2);assert.equal(rows.length,2);
 assert.equal((await call({...parcel,parcel_size:'large'})).status,409);
 assert.equal((await call({...parcel,recipient_alias:'Changed'})).status,409);
 assert.equal(routes,2);
 authorized=false;assert.equal((await call(parcel)).status,401);
 console.log('PASS: capability, auth, input checks, ride compatibility, idempotency, server response, minimal output (mock only).');
})().catch(e=>{console.error(e);process.exitCode=1;});
