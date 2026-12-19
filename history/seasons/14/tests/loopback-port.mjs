import {test} from 'node:test';
import assert from 'node:assert/strict';
import {createService} from '../source/app/server.js';

// Simulate a low dynamic TCP range without changing the OS or taking a fixed port.
for(const buildMode of ['dev','demo']) test(buildMode + ' retries a reserved ephemeral port before advertising the address',async t=>{
  const service=createService({buildMode,host:'127.0.0.1',port:0});
  t.after(()=>service.close());
  const server=service.server, realAddress=server.address.bind(server);
  const listening=server.listeners('listening'), errors=server.listeners('error');
  let probes=0;
  const sequence=[6000,6665,6666,6667,6668,6669,10080];
  server.address=()=>{
    const actual=realAddress();
    if(!actual)return actual;
    const port=sequence[probes++];
    return port?{...actual,port}:actual;
  };
  const addr=await service.listen();
  assert.ok(probes>sequence.length);
  assert.equal(addr.port,realAddress().port);
  assert.equal(addr.address,'127.0.0.1');
  assert.deepEqual(server.listeners('listening'),listening);
  assert.deepEqual(server.listeners('error'),errors);
  const url='http://127.0.0.1:'+addr.port+'/api/health';
  const response=await fetch(url,{headers:{connection:'close'},signal:AbortSignal.timeout(8000)});
  assert.equal(response.status,200);
  const data=await response.json();
  assert.ok(data.ok&&data.buildMode===buildMode);
});
test('a blocked saved port is rejected before binding and an automatic retry works',async t=>{
  const service=createService({buildMode:'demo',port:0});
  t.after(()=>service.close());
  const server=service.server, realListen=server.listen.bind(server);
  let attempted=0;
  server.listen=(port,...args)=>{
    if(port!==0){attempted++;throw Error('tried to bind reserved port');}
    return realListen(port,...args);
  };
  for(const port of [1719,2049,5060,6000,6667,6697,10080]){
    await assert.rejects(service.listen(port),{code:'EBROWSERPORT'});
  }
  assert.equal(attempted,0);
  assert.ok((await service.listen(0)).port>0);
});
test('a busy address releases listeners before the same service retries',async t=>{
  const one=createService({buildMode:'demo',port:0});
  const two=createService({buildMode:'demo',port:0});
  t.after(async()=>{await two.close();await one.close();});
  const addr=await one.listen(), server=two.server;
  const before=server.listeners('listening');
  await assert.rejects(two.listen(addr.port),{code:'EADDRINUSE'});
  assert.deepEqual(server.listeners('listening'),before);
  const retry=await two.listen(0);
  assert.notEqual(retry.port,addr.port);
  assert.equal(retry.address,addr.address);
  assert.deepEqual(server.listeners('listening'),before);
});
