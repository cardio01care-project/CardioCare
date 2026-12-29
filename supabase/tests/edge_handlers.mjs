// Node 26. Execute the actual handler bodies with an injected SDK double.
import {stripTypeScriptTypes} from 'node:module';
import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';
function load(name,client){
  let handler;
  const source=readFileSync(new URL('../functions/'+name+'/index.ts',import.meta.url),'utf8')
    .replace(/^import .*;$/m,'');
  Function('Deno','createClient',stripTypeScriptTypes(source))(
    {serve:f=>handler=f,env:{get:()=> 'fixture-secret'}},()=>client);
  return async (body,status,token='ok')=>{
    const res=await handler(new Request('http://localhost',{method:'POST',
      headers:token?{Authorization:'Bearer '+token}:{},body:JSON.stringify(body)}));
    assert.equal(res.status,status);
    const raw=await res.text();
    assert.ok(!raw.includes('fixture-secret'));
    return JSON.parse(raw);
  };
}
let role=null,created=false,used=false;
const sdk={
  from:()=>({select:()=>({eq:(_,id)=>({maybeSingle:async()=>({data:id==='d'?role:{role:'secretary',is_active:false}})})})}),
  auth:{
    getUser:async t=>({data:{user:t==='ok'?{id:'d',user_metadata:{role:'doctor'}}:null}}),
    admin:{
      createUser:async b=>{
        assert.equal(b.app_metadata.requested_by,'d');
        assert.equal(b.email_confirm,false);
        assert.equal(b.app_metadata.cardio_request,'pending_secretary');
        if(created)return {error:{code:'email_exists'}};
        created=true;return {data:{user:{id:'s'}}};
      },
      updateUserById:async()=>({error:null})
    }
  },
  rpc:async (_,b)=>{
    if(used||b.supplied!=='A'.repeat(24))return {data:null};
    used=true;return {data:'p'};
  }
};
const create=load('create-secretary',sdk);
const body={name:'Test',email:'a@example.invalid'};
await create(body,401,null);
await create(body,401,'invalid');
await create(body,403);
for(const r of ['doctor','secretary','patient']){
  role={role:r,is_active:r!=='doctor'};
  await create(body,403);
}
role={role:'doctor',is_active:true};
await create({...body,doctor_id:'other'},400);
await create({...body,password:'Fixture-Password-2026!'},400);
assert.equal((await create(body,201)).status,'pending_activation');
await create(body,409);
const reset=load('reset-with-code',sdk);
const data={login:body.email,new_password:'Reset-Fixture-Password-2026!',code:'A'.repeat(24)};
await reset({...data,code:'B'.repeat(24)},400,null);
assert.ok((await reset(data,200,null)).new_code);
await reset(data,400,null);
console.log('PASS handler scenarios (mock SDK only)');
