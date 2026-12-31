import {createServer} from 'node:http';
import {createPrivateKey} from 'node:crypto';
import {lstatSync,readFileSync,realpathSync} from 'node:fs';
import {isAbsolute,join,sep} from 'node:path';
import {makeVault,accountHandler} from './recovery.mjs';

process.umask(0o077);
const {DAP_ISSUER, DAP_CLIENT, DAP_AUDIENCE, DAP_SIGNER_FILE, DAP_STORAGE} = process.env;
try {
  const project=realpathSync(join(import.meta.dirname,'..'))+sep;
  function privatePath(file,folder){
    if(!file || !isAbsolute(file) || realpathSync(file)!==file ||
        (file+sep).startsWith(project))throw Error();
    const info=lstatSync(file);
    if((info.mode&0o077)!==0 || !(folder?info.isDirectory():info.isFile()))throw Error();
  }
  privatePath(DAP_SIGNER_FILE,false);
  privatePath(DAP_STORAGE,true);
  const vault=makeVault({issuer:DAP_ISSUER,audience:DAP_AUDIENCE,client:DAP_CLIENT,
    database:join(DAP_STORAGE,'recovery.sqlite'), signer:createPrivateKey(readFileSync(DAP_SIGNER_FILE))});
  // A separately managed HTTPS reverse proxy must terminate TLS and limit requests.
  const server=createServer({requestTimeout:10000,headersTimeout:8000},accountHandler(vault));
  server.on('error',()=>{console.error('Recovery server unavailable.');process.exitCode=1;});
  server.listen(8789,'127.0.0.1');
  for(const s of ['SIGINT','SIGTERM'])process.once(s,()=>server.close(()=>vault.close()));
} catch {
  console.error('Check account service configuration and private paths.');
  process.exitCode=1;
}
