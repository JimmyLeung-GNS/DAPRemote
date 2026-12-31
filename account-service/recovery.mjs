// Separate from the DX340 and Bluetooth. Never receives the recovery phrase,
// decrypted seed, music, installation credentials or player identifiers.
import { createHash, createPublicKey, sign, verify } from 'node:crypto';
import { createRemoteJWKSet, jwtVerify } from 'jose';
import { DatabaseSync } from 'node:sqlite';

const result = (status, body) => ({status, body});
const hash = str => createHash('sha256').update(str).digest('hex');
const receiptLifetime = 1825 * 86400;
function check(ok) {
  if (!ok) throw new Error('Invalid account request');
}

function base64(text, size) {
  check(typeof text === 'string' && text.length === Math.ceil(size / 3) * 4);
  const raw = Buffer.from(text, 'base64');
  check(raw.length === size && raw.toString('base64') === text);
  return raw;
}

function validateBox(data) {
  check(data && Object.keys(data).sort().join(',') === 'box,key,nonce,salt');
  base64(data.key, 32);
  base64(data.salt, 16);
  base64(data.nonce, 12);
  base64(data.box, 48);
  return data;
}

function proofFor(data, token, purpose) {
  check(data && Object.keys(data).sort().join(',') === 'box,key,nonce,proof,salt');
  const {proof, ...box} = data;
  const {key, salt, nonce, box: ciphertext} = validateBox(box);
  const pub = createPublicKey({format:'jwk',key:{
    kty:'OKP', crv:'Ed25519', x:base64(key,32).toString('base64url')
  }});
  const message = [purpose,key,salt,nonce,ciphertext,hash(token)].join('|');
  check(verify(null,Buffer.from(message,'ascii'),pub,base64(proof,64)));
  return box;
}

export function makeVault({database, signer, issuer, audience, client, keySet, now = () => new Date()}) {
  const domain = new URL(issuer);
  check(domain.protocol === 'https:' && domain.origin + '/' === issuer);
  check(typeof client === 'string' && /^[a-zA-Z0-9_-]{8,160}$/.test(client));
  const api = new URL(audience);
  check(api.protocol === 'https:' && api.origin === audience && !api.port && !domain.port);
  check(signer?.type === 'private' && signer.asymmetricKeyType === 'ed25519');
  // The verifier's key source is fixed by the operator, never by token headers.
  const jwks = keySet ?? createRemoteJWKSet(new URL('/.well-known/jwks.json',issuer), {timeoutDuration:5000});
  const db = new DatabaseSync(database);
  db.exec('PRAGMA secure_delete=ON; CREATE TABLE IF NOT EXISTS owners (subject TEXT PRIMARY KEY, sealed TEXT NOT NULL) STRICT;');
  const read = db.prepare('SELECT sealed FROM owners WHERE subject = ?');
  const insert = db.prepare('INSERT INTO owners (subject, sealed) VALUES (?, ?) ON CONFLICT(subject) DO NOTHING');
  const remove = db.prepare('DELETE FROM owners WHERE subject = ? AND sealed = ?');

  function issue(box) {
    validateBox(box);
    const start = Math.floor(now().getTime()/1000);
    const text = ['DAC1',start,start+receiptLifetime,box.key].join('|');
    const signature = sign(null, Buffer.from(text,'ascii'), signer).toString('base64');
    return result(200, {format:'DAB1',...box,grant:text+'|'+signature});
  }

  async function handle(method, authorization, request) {
    let subject, token;
    try {
      check(typeof authorization==='string' && authorization.length < 8192 &&
        /^Bearer [A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(authorization));
      token = authorization.slice(7);
      const {payload} = await jwtVerify(token,jwks,{
        algorithms:['RS256'],issuer,audience,currentDate:now(),
        requiredClaims:['exp','sub','iat','azp','scope'],maxTokenAge:300
      });
      check(payload.azp === client && typeof payload.sub === 'string' && payload.sub.length>=1 &&
        payload.sub.length<=512 && typeof payload.scope === 'string' &&
        payload.scope.split(' ').includes('manage:recovery'));
      // An email address is not an account identifier. Never merge providers implicitly.
      subject = hash(JSON.stringify([issuer,payload.sub]));
    } catch {
      return result(401,{error:'sign_in_again'});
    }
    if(method==='GET') {
      const row=read.get(subject);
      return row ? issue(JSON.parse(row.sealed)) : result(404,{error:'no_backup'});
    }
    if(method!=='POST' && method!=='DELETE')return result(405,{error:'method'});
    let box;
    try {
      const verified = proofFor(request,token,method==='POST'?'DAP-BACKUP-1':'DAP-DELETE-1');
      // Store a single canonical shape. No owner-provided filenames or destinations.
      const {key,salt,nonce,box:body} = verified;
      box={key,salt,nonce,box:body};
    } catch {
      return result(400,{error:'bad_backup'});
    }
    if(method==='DELETE'){
      return remove.run(subject, JSON.stringify(box)).changes===1 ?
        result(200,{removed:true}) : result(409,{error:'backup_changed'});
    }
    // A stale or interrupted first login must never overwrite an existing backup.
    const receipt=issue(box);
    return insert.run(subject,JSON.stringify(box)).changes===1 ?
      receipt : result(409,{error:'backup_exists'});
  }
  return {handle, close:()=>db.close()};
}

export function accountHandler(vault) {
  return async (req,res) => {
    const send = ({status,body}) => {
      res.writeHead(status,{'Content-Type':'application/json', 'Cache-Control':'no-store',
        'X-Content-Type-Options':'nosniff', 'Referrer-Policy':'no-referrer'});
      res.end(JSON.stringify(body));
    };
    try {
      if(req.url!=='/v1/owner' || req.headers.origin || req.headers['content-encoding'])
        return send(result(404,{error:'unsupported'}));
      if(req.method!=='GET' && req.headers['content-type']?.split(';')[0]!=='application/json')
        return send(result(415,{error:'json_required'}));
      const chunks=[];
      let size=0;
      for await (const chunk of req){
        size+=chunk.length;
        if(size>2048)return send(result(413,{error:'too_large'}));
        chunks.push(chunk);
      }
      let data;
      try{
        if(size) data=JSON.parse(Buffer.concat(chunks).toString('utf8'));
      }catch{return send(result(400,{error:'bad_request'}));}
      send(await vault.handle(req.method,req.headers.authorization,data));
    } catch {
      if(!res.headersSent)send(result(503,{error:'unavailable'}));
      else res.destroy();
    }
  };
}
