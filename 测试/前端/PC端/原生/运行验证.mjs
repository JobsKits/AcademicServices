import {spawn} from 'node:child_process';
import {mkdtemp, mkdir, cp, readFile, writeFile} from 'node:fs/promises';
import {get} from 'node:https';
import {tmpdir} from 'node:os';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import net from 'node:net';

const here=path.dirname(fileURLToPath(import.meta.url));
const root=path.resolve(here,'../../../..');
const pc=path.join(root,'代码/项目代码/前端/PC端');
const backend=path.join(root,'代码/项目代码/后端/后端代码');
const work=await mkdtemp(path.join(tmpdir(),'zhixu-native-contract-'));
const run=(cmd,args,options={})=>new Promise((resolve,reject)=>{
  const process=spawn(cmd,args,{stdio:'inherit',...options});
  process.on('error',reject);
  process.on('exit',(code,signal)=>code===0?resolve():reject(new Error(`${cmd} failed (${code??signal})`)));
});
const xml=s=>s.replaceAll('&','&amp;').replaceAll('"','&quot;').replaceAll('<','&lt;');
const binary=path.join(work,process.platform==='win32'?'server.exe':'server');
await run(process.env.GO_BIN??'go',['build','-o',binary,'./cmd/server'],{cwd:backend});
const tls=path.join(work,'tls');
await run(binary,['-prepare-debug-tls',tls],{cwd:backend});
const rootCertificate=path.join(tls,'root-ca.cer');
const ca=await readFile(path.join(tls,'root-ca.pem'));
const readHTTPS=url=>new Promise((resolve,reject)=>{
  const request=get(url,{ca},response=>{
    response.setEncoding('utf8');
    let body='';
    response.on('data',chunk=>body+=chunk);
    response.on('error',reject);
    response.on('end',()=>resolve({status:response.statusCode,body}));
  });
  request.on('error',reject);
});

async function withServer(client,verify){
  const probe=net.createServer();
  await new Promise((resolve,reject)=>{
    probe.once('error',reject);
    probe.listen(0,'127.0.0.1',resolve);
  });
  const port=probe.address().port;
  await new Promise(resolve=>probe.close(resolve));
  const origin=`https://127.0.0.1:${port}`;
  const base=origin+'/api/v1';
  const server=spawn(binary,[],{cwd:backend,stdio:['ignore','pipe','pipe'],env:{
    ...process.env,APP_ENV:'test',DEMO_MODE:'1',DEMO_CUSTOMER_PASSWORD:'demo-customer',DATABASE_URL:'',
    SMTP_HOST:'',SMTP_PORT:'',SMTP_USERNAME:'',SMTP_PASSWORD:'',SMTP_FROM:'',SMTP_TLS_MODE:'',
    DATA_DIR:path.join(work,client+'-data'),LISTEN_ADDR:`127.0.0.1:${port}`,
    LOCAL_TLS_CERT:path.join(tls,'server.pem'),LOCAL_TLS_KEY:path.join(tls,'server.key')
  }});
  let output='';
  server.stdout.on('data',buffer=>output+=buffer);
  server.stderr.on('data',buffer=>output+=buffer);
  const exited=new Promise(resolve=>{
    server.once('error',error=>{output+=error.message;resolve();});
    server.once('exit',resolve);
  });
  const cleanup=()=>{if(server.exitCode===null&&server.signalCode===null)server.kill('SIGTERM');};
  process.on('SIGINT',cleanup);
  process.on('SIGTERM',cleanup);
  try{
    let ready=false;
    for(let i=0;i<100;i++){
      if(server.exitCode!==null||server.signalCode!==null)throw new Error('Temporary server failed: '+output);
      try{const response=await readHTTPS(base+'/products');if(response.status===200){ready=true;break;}}catch{}
      await new Promise(resolve=>setTimeout(resolve,100));
    }
    if(!ready)throw new Error('Temporary server did not become ready: '+output);
    const web=await readHTTPS(origin+'/client/');
    if(web.status!==200||!web.body.includes('src="shop.js"'))throw new Error('Go /client/ did not serve the standard Web');
    await verify(base);
  }finally{
    cleanup();
    await exited;
    process.off('SIGINT',cleanup);
    process.off('SIGTERM',cleanup);
  }
}

if(process.platform==='darwin'){
  const swift=path.join(work,'swift');await mkdir(swift);
  for(const file of ['shop_strings.json','products.json'])await cp(path.join(pc,'Web/Assets',file),path.join(swift,file));
  await run('xcrun',['swiftc','-parse-as-library','-swift-version','5',path.join(pc,'MacOS/Sources/Models.swift'),path.join(pc,'MacOS/Sources/LocalDemoAuth.swift'),path.join(pc,'MacOS/Sources/ShopStore.swift'),path.join(here,'StoreSmoke.swift'),'-o',path.join(swift,'StoreSmoke')]);
  await withServer('swift',base=>run(path.join(swift,'StoreSmoke'),[base,rootCertificate]));
}
const csharp=path.join(work,'csharp');await mkdir(csharp);
const project=`<Project Sdk="Microsoft.NET.Sdk"><PropertyGroup><OutputType>Exe</OutputType><TargetFramework>net11.0</TargetFramework><Nullable>enable</Nullable><ImplicitUsings>enable</ImplicitUsings></PropertyGroup><ItemGroup><Compile Include="${xml(path.join(pc,'Windows/ShopStore.cs'))}"/><Compile Include="${xml(path.join(pc,'Windows/LocalDemoAuth.cs'))}"/><Compile Include="${xml(path.join(here,'StoreSmoke.cs'))}"/><Content Include="${xml(path.join(pc,'Web/Assets/*.json'))}" Link="Assets/%(Filename)%(Extension)" CopyToOutputDirectory="PreserveNewest"/></ItemGroup></Project>`;
await writeFile(path.join(csharp,'Smoke.csproj'),project);
await withServer('csharp',base=>run('dotnet',['run','--project',path.join(csharp,'Smoke.csproj'),'--',base,rootCertificate]));
console.log('PASS native stores and actual Go /client/ route. Isolated fixtures retained at '+work);
