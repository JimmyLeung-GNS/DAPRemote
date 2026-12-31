import {test,after} from 'node:test';
import {strict as assert} from 'node:assert';
import {once} from 'node:events';
import {mkdtempSync,readFileSync,rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createServer} from 'node:http';
import {createHash,generateKeyPairSync,randomBytes,sign,verify} from 'node:crypto';
import {SignJWT,createLocalJWKSet,exportJWK} from 'jose';
import {makeVault,accountHandler} from '../recovery.mjs';

const issuer='https://login.example.invalid/',audience='https://recovery.example.invalid',client='test-mobile';
const identity=generateKeyPairSync('rsa',{modulusLength:2048});
const service=generateKeyPairSync('ed25519');
const keySet=createLocalJWKSet({keys:[await exportJWK(identity.publicKey)]});
const vault=makeVault({issuer,audience,client,keySet,signer:service.privateKey,database:':memory:'});
after(()=>vault.close());
async function login(sub,claims={},key=identity.privateKey) {
  const now=Math.floor(Date.now()/1000);
  return 'Bearer '+await new SignJWT({iss:issuer,sub,aud:audience,iat:now,exp:now+200,
    azp:client,scope:'openid manage:recovery',...claims})
    .setProtectedHeader({alg:'RS256'}).sign(key);
}
function sealed(authorization){
  const owner=generateKeyPairSync('ed25519');
  const key=Buffer.from(owner.publicKey.export({format:'jwk'}).x,'base64url').toString('base64');
  const wrap=n=>randomBytes(n).toString('base64');
  const envelope={key,salt:wrap(16),nonce:wrap(12),box:wrap(48)};
  function signed(purpose,auth=authorization){
    const hash=createHash('sha256').update(auth.slice(7)).digest('hex');
    const proof=sign(null,Buffer.from([purpose,...Object.values(envelope),hash].join('|')),owner.privateKey);
    return {...envelope,proof:proof.toString('base64')};
  }
  return {put:signed('DAP-BACKUP-1'),remove:signed('DAP-DELETE-1')};
}

test('separate subjects, portable signed receipt and no replacement',async()=>{
  const auth=await login('apple|one',{email:'same@example.invalid'});
  const other=await login('google|two',{email:'same@example.invalid'});
  const {put,remove}=sealed(auth);
  assert.equal((await vault.handle('GET',auth)).status,404);
  const [a,b]=await Promise.all([put,put].map(p=>vault.handle('POST',auth,p)));
  assert.equal(a.status,200);
  assert.equal(b.status,409);
  const data=(await vault.handle('GET',auth)).body;
  assert.deepEqual(Object.keys(data).sort(),['box','format','grant','key','nonce','salt']);
  const parts=data.grant.split('|');
  const sig=Buffer.from(parts.pop(),'base64');
  assert.equal(parts[0],'DAC1');
  assert.equal(parts[3],put.key);
  assert.equal(parts[2]-parts[1],1825*86400);
  assert.ok(verify(null,Buffer.from(parts.join('|')),service.publicKey,sig));
  assert.equal(data.box,put.box);
  assert.equal((await vault.handle('GET',other)).status,404);
  assert.equal((await vault.handle('POST',other,put)).status,400);
  assert.equal((await vault.handle('DELETE',auth,put)).status,400);
  assert.equal((await vault.handle('DELETE',auth,sealed(auth).remove)).status,409);
  assert.equal((await vault.handle('DELETE',auth,remove)).status,200);
  assert.equal((await vault.handle('GET',auth)).status,404);
});

test('only an HTTPS origin can receive the backup access token',()=>{
  for(const url of ['http://api.example.invalid', 'https://person@api.example.invalid',
      'https://api.example.invalid/path', 'https://api.example.invalid?query=1']){
    assert.throws(()=>makeVault({issuer,audience:url,client,keySet,signer:service.privateKey,database:':memory:'}));
  }
});

test('identity token, stale sign-in, missing scope, altered box and extra fields are rejected',async()=>{
  for(const invalid of [{aud:client},{sub:''},{azp:'different'},{iat:1},{iss:'https://elsewhere.invalid/'},{exp:2},{scope:'read:only'}]){
    assert.equal((await vault.handle('GET',await login('tester',invalid))).status,401);
  }
  assert.equal((await vault.handle('GET','')).status,401);
  const auth=await login('tester');
  const {put}=sealed(auth);
  for(const change of [{salt:''},{box:randomBytes(48).toString('base64')},{extra:'discard'},{key:put.key+'='},{nonce:put.nonce+'\n'},{proof:null}]){
    assert.equal((await vault.handle('POST',auth,{...put,...change})).status,400);
  }
  assert.equal((await vault.handle('GET',auth)).status,404);
});

test('restart reloads only the sealed record and preserves distinct providers',async()=>{
  const folder=mkdtempSync(join(tmpdir(),'dap-synthetic-'));
  const database=join(folder,'test.sqlite');
  const open=()=>makeVault({issuer,audience,client,keySet,signer:service.privateKey,database});
  let first,second;
  try {
    const auth=await login('apple|synthetic-record',{email:'unshared@example.invalid'});
    const {put,remove}=sealed(auth);
    first=open();
    assert.equal((await first.handle('POST',auth,put)).status,200);
    first.close();first=null;
    const raw=readFileSync(database);
    for(const text of [auth.slice(7),put.proof,'apple|synthetic-record','unshared@example.invalid']){
      assert.equal(raw.includes(Buffer.from(text)),false);
    }
    second=open();
    const restored=await second.handle('GET',auth);
    assert.equal(restored.status,200);
    for(const field of ['key','nonce','box','salt'])assert.equal(restored.body[field],put[field]);
    assert.equal((await second.handle('GET',await login('google|synthetic-record'))).status,404);
    assert.equal((await second.handle('DELETE',auth,remove)).status,200);
  } finally {
    first?.close();second?.close();
    rmSync(folder,{recursive:true,force:true});
  }
});

test('loopback transport handles limits and no-store, then shuts down',async()=>{
  const server=createServer(accountHandler(vault));
  server.listen(0,'127.0.0.1');
  try{
    await once(server,'listening');
    const url='http://127.0.0.1:'+server.address().port+'/v1/owner';
    const auth=await login('transport');
    const headers={authorization:auth,'content-type':'application/json'};
    assert.equal((await fetch(url)).status,401);
    const data=await fetch(url,{method:'POST',headers,body:JSON.stringify(sealed(auth).put)});
    assert.equal(data.status,200);
    assert.equal(data.headers.get('cache-control'),'no-store');
    assert.equal((await data.json()).format,'DAB1');
    assert.equal((await fetch(url+'?x=1',{headers})).status,404);
    const error=await fetch(url,{method:'POST',headers,body:'x'.repeat(2049)});
    assert.equal(error.status,413);
  }finally{
    server.closeAllConnections();
    await new Promise(resolve=>server.close(resolve));
    assert.equal(server.listening,false);
  }
});
