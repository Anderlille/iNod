import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createHash, webcrypto} from 'node:crypto';
const account = '../Sources/NodeSeekClient/Website/AccountScripts.swift';
function extract(name, path = account) {
  const source = readFileSync(new URL(path, import.meta.url), 'utf8').replace(/\r\n/g, '\n');
  const declaration = new RegExp(String.raw`^[ \t]*static[ \t]+let[ \t]+${name}[ \t]*=[ \t]*#"""\n([\s\S]*?)\n([ \t]*)"""#`, 'm');
  const match = source.match(declaration);
  assert.ok(match, `Could not find Swift script "${name}" in ${path}`);
  const [, script, indentation] = match;
  return script.split('\n').map(line => line.startsWith(indentation) ? line.slice(indentation.length) : line).join('\n');
}
const AsyncFunction = Object.getPrototypeOf(async function(){}).constructor;
const run = new AsyncFunction('path','method','body','headers','fetch','location','navigator','localStorage','crypto',extract('request'));
const storage = new Map();
const localStorage = {getItem:key=>storage.get(key)??null,setItem:(key,value)=>storage.set(key,value),removeItem:key=>storage.delete(key)};
const origin = 'https://www.nodeseek.com';
const agent = 'NodeSeek script test';
let captured, reply = {success:true}, status = 200;
const fetch = async (path,options)=>{ captured={path,options};return {ok:status<400,status,headers:{get:()=>null},json:async()=>reply}; };
const request = async (path,method='GET',body='')=>JSON.parse(await run(path,method,body,{},fetch,{origin},{userAgent:agent},localStorage,webcrypto));
for (const [path,method,body] of [['/api/vote/info/456','GET',''],['/api/vote/voteforitem','POST','{"ids":[1,2]}'],['/api/stardust/send','POST','{"diff":5,"member_id":9,"ref_id":100}']]) {
  assert.equal((await request(path,method,body)).success,true);
  const expected=createHash('sha1').update([method,new URL(path,origin).href,agent,body].join('\n\n')).digest('hex');
  assert.equal(captured.options.headers['x-dynamic-sign'],expected);
  assert.equal(captured.options.credentials,'same-origin');
  assert.equal(captured.options.body,body||undefined);
}
await request('/api/account/find/test');
assert.equal(captured.options.headers['x-dynamic-sign'],undefined);
assert.match((await request('/api/invite/buyOne','POST','{"payment":"coin"}')).__error,/验证/);
storage.set('csrf_token','test-token');
await request('/api/invite/buyOne','POST','{"payment":"coin"}');
assert.equal(captured.options.headers['x-csrf-token'],'test-token');
assert.equal(captured.options.headers['x-csrf-challenge'],'simple-token');
status=403; reply={success:false,message:'请完成官网验证'};
assert.equal((await request('/api/vote/info/456')).__needsWebsite,true);
status=200;reply={success:false,message:'尚未开放'};
assert.equal((await request('/api/account/example')).__error,'尚未开放');
const htmlChallenge=JSON.parse(await run('/api/vote/info/456','GET','',{},async()=>({ok:false,status:403,headers:{get:()=>null},json:async()=>{throw new SyntaxError('HTML challenge');}}),{origin},{userAgent:agent},localStorage,webcrypto));
assert.equal(htmlChallenge.__needsWebsite,true);
const action = new AsyncFunction('path','body','headers','fetch',extract('action'));
for (const code of [400,403,500]) {
  status=code;reply={success:false,message:'具体拒绝原因'};
  const result=JSON.parse(await action('/api/notification/message/send','{"receiverUid":9,"content":"test","markdown":false}',{},fetch));
  assert.equal(result.__error,'具体拒绝原因');
  assert.equal(result.__needsWebsite,code===403);
}
status=200;reply={success:true};
await action('/api/notification/message/markViewed?all=true','',{},fetch);
assert.equal(captured.options.body,undefined);
assert.equal(captured.options.headers['Content-Type'],undefined);
await request('/api/account/unbind-telegram','POST');
assert.equal(captured.options.body,undefined);
const readBoard = new AsyncFunction('path','kind','page','fetch',extract('read'));
async function attendance(record) {
  const board = {record,total:0,list:[]};
  return JSON.parse(await readBoard('/api/attendance/board?page=1','attendance',1,
    async () => ({ok:true,json:async () => board})));
}
assert.equal((await attendance(null)).gain,null);
assert.equal((await attendance({gain:0})).gain,0);
assert.equal((await attendance({gain:'5'})).gain,5);
assert.equal((await attendance({gain:9})).gain,9);
assert.ok((await attendance(undefined)).__error);
assert.ok((await attendance({})).__error);
for (const random of [false,true]) {
  const path = '/api/attendance?random='+random;
  const result = JSON.parse(await action(path,'',{},async (url,options)=>{
    assert.equal(url,path);
    assert.equal(options.method,'POST');
    assert.equal(options.body,undefined);
    return {ok:true,json:async()=>({success:true,current:123})};
  }));
  assert.equal(result.current,123);
}
const avatar=new AsyncFunction('encoded','fetch',extract('uploadAvatar'));
assert.equal(JSON.parse(await avatar('AA==',fetch)).success,true);
assert.equal(captured.path,'/api/avatar/upload');
assert.deepEqual([...captured.options.body.keys()],['token','name','img']);
assert.equal(captured.options.body.get('token'),'123456798');
assert.equal(captured.options.body.get('name'),'avatar');
assert.equal(captured.options.body.get('img').type,'image/png');
assert.equal(captured.options.headers['x-csrf-challenge'],'simple-token');
const site='../Sources/NodeSeekClient/Website/SiteScripts.swift';
status=400;reply={success:false,message:'鸡腿不足'};
const post=new AsyncFunction('path','body','fetch',extract('post',site));
assert.equal(JSON.parse(await post('/api/statistics/like','{}',fetch)).__error,'鸡腿不足');
const get=new AsyncFunction('path','fetch',extract('get',site));
assert.equal(JSON.parse(await get('/api/progress/today',fetch)).__error,'鸡腿不足');
const loginSource='../Sources/NodeSeekClient/Session/SignInScripts.swift';
const login=new AsyncFunction('body','token','fetch','location',extract('submit',loginSource));
status=200;reply={success:true,need2FA:true,otpSession:'example-session'};
const first=JSON.parse(await login('{"username":"example","password":"sample"}','example-verification',fetch,{origin}));
assert.equal(first.need2FA,true);
assert.equal(first.otpSession,'example-session');
assert.equal(captured.path,'/api/account/signIn');
assert.equal(captured.options.credentials,'same-origin');
assert.equal(captured.options.headers['x-captcha-token'],'example-verification');
assert.equal(captured.options.headers['x-captcha-source'],'turnstile');
reply={success:true};
await login('{"otp_code":"123456","otp_session":"example-session"}','',fetch,{origin});
assert.equal(captured.options.headers['x-captcha-token'],undefined);
assert.deepEqual(JSON.parse(captured.options.body),{otp_code:'123456',otp_session:'example-session'});
status=403;reply={success:false,message:'OTP_EXPIRED_OR_NOT_EXIST'};
assert.equal(JSON.parse(await login('{}','',fetch,{origin})).message,'OTP_EXPIRED_OR_NOT_EXIST');
assert.match(JSON.parse(await login('{}','',fetch,{origin:'https://example.com'})).__error,/地址/);
console.log('Website request checks passed: signing, server errors, empty-body actions, attendance records and both reward modes, avatar multipart, and both sign-in steps. No network requests sent.');
