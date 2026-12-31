// Offline interoperability check. Pipe test-only values directly between the
// real Dart codec and a private in-memory test instance of the backup service.
import {strict as assert} from 'node:assert';
import {spawn} from 'node:child_process';
import {once} from 'node:events';
import {createInterface} from 'node:readline';
import {createPublicKey,generateKeyPairSync,randomBytes,verify} from 'node:crypto';
import {resolve} from 'node:path';
import {writeFileSync} from 'node:fs';
import {SignJWT,createLocalJWKSet,exportJWK} from 'jose';
import {makeVault} from './recovery.mjs';

const identity=generateKeyPairSync('rsa',{modulusLength:2048});
const service=generateKeyPairSync('ed25519');
const phone=generateKeyPairSync('ec',{namedCurve:'prime256v1'});
const issuer='https://login.example.invalid/',audience='https://recovery.example.invalid',client='test-mobile';
const keySet=createLocalJWKSet({keys:[await exportJWK(identity.publicKey)]});
const vault=makeVault({issuer,audience,client,keySet,signer:service.privateKey,database:':memory:'});
const signer=Buffer.from(service.publicKey.export({format:'jwk'}).x,'base64url').toString('base64');
const appKey=phone.publicKey.export({type:'spki',format:'der'}).toString('base64');
const binding=randomBytes(32).toString('base64')+'|'+appKey;
const now=Math.floor(Date.now()/1000);
const token=await new SignJWT({iss:issuer,sub:'test-only',aud:audience,iat:now,exp:now+200,
  azp:client,scope:'openid manage:recovery'}).setProtectedHeader({alg:'RS256'}).sign(identity.privateKey);
const child=spawn('dart',['tool/check_account_wire.dart'],{
  cwd:resolve(import.meta.dirname,'../phone'),stdio:['pipe','pipe','pipe'],
  timeout:120000
});
const finished=once(child,'close');
const pipe=createInterface({input:child.stdout});
child.stderr.resume();
const input=pipe[Symbol.asyncIterator]();
const send=data=>child.stdin.write(JSON.stringify(data)+'\n');
async function receive(){
  const next=await input.next();
  if(next.done || next.value.length>2048)throw Error('Mobile peer unavailable');
  return JSON.parse(next.value);
}
try {
  send({issuer:signer,binding,token});
  const request=await receive();
  const created=await vault.handle('POST','Bearer '+token,request);
  assert.equal(created.status,200);
  const reply=await vault.handle('GET','Bearer '+token);
  assert.equal(reply.status,200);
  send(reply.body);
  child.stdin.end();
  const {proof}=await receive();
  const parts=proof.split('|');
  const signature=Buffer.from(parts.pop(),'base64');
  assert.equal(parts.join('|'),reply.body.grant);
  const pub=createPublicKey({format:'jwk',key:{
    kty:'OKP',crv:'Ed25519',x:Buffer.from(request.key,'base64').toString('base64url')
  }});
  const message=Buffer.from('DAP-ACCOUNT-PAIR-1|'+reply.body.grant+'|'+binding,'ascii');
  assert.ok(verify(null,message,pub,signature));
  assert.equal((await finished)[0],0);
  if(process.argv[2]==='--public-fixture'){
    const out=resolve(import.meta.dirname,'../android/host-app/src/test/resources/account-interoperability.json');
    // Nothing usable for recovery or renewal is written. Creation only.
    writeFileSync(out,JSON.stringify({signer,binding,proof,checkedAt:Date.now()},null,2)+'\n',{flag:'wx'});
  }
  console.log('Verified mobile creation, account storage, local restore and signed session proof.');
} finally {
  vault.close();
  pipe.close();
  if(!child.stdin.writableEnded)child.stdin.end();
  if(child.exitCode===null && child.signalCode===null)child.kill();
  await finished;
}
