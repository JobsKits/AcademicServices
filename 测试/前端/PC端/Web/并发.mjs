// Created by Jobs on 2026年11月18日，星期三.
// Run with Node.js; the DOM and transport fixtures never contact a real service.
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import path from 'node:path';
import vm from 'node:vm';
import { randomUUID } from 'node:crypto';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const web = path.resolve(here, '../../../../代码/项目代码/前端/PC端/Web');
const original = await fs.readFile(path.join(web, 'shop.js'), 'utf8');
const preferences = await fs.readFile(path.join(web, 'preferences.js'), 'utf8');
const orderChat = await fs.readFile(path.join(web, 'order-chat.js'), 'utf8');
const resources = Object.fromEntries(await Promise.all(['products.json', 'shop_strings.json'].map(async file => [file, JSON.parse(await fs.readFile(path.join(web, 'Assets', file), 'utf8'))])));
const product = resources['products.json'][0];
const order = (id = 'order10', version = 1) => ({ id, version, product_snapshot: structuredClone(product), amount_minor: product.price_minor, status: 'pending_payment', fulfillment_status: 'pending', editable: true });
const createBody = () => ({ product_id: product.id, product_version: product.version, requirements: 'Concurrency fixture', contact: 'fixture' });
const deferred = () => {
  let resolve, reject;
  const promise = new Promise((ok, no) => { resolve = ok; reject = no; });
  return { promise, resolve, reject };
};

async function fixture({noRandomUUID = false, savedApi, guest = false, initialHash = guest ? '#home' : '#orders', carousel = false, mobile = true, ticket, protocol='https:'} = {}) {
  const elements = new Map();
  const listeners = new Map();
  const timers = new Map();
  const calls = [];
  let hash = initialHash;
  let hovered = false;
  const location = { protocol, origin: protocol+'//fixture.test', pathname:'/client/', search:'',
    get hash() { return hash; }, set hash(value) { hash=value.startsWith('#')?value:'#'+value; } };
  let marker=ticket?{content:ticket,remove(){marker=null;}}:null;
  const motion = { matches: !carousel, addEventListener(name, handler) { listeners.set('motion-'+name, handler); } };
  const element = selector => {
    if (!elements.has(selector)) elements.set(selector, {
      dataset: {}, files: [], value: '', open: false, disabled: false, hidden: true, textContent: '', innerHTML: '', closeCount: 0,
      querySelector: sub => element(selector+' '+sub), querySelectorAll: () => [],
      setAttribute(name, value) { this[name]=value; }, addEventListener() {},
      setCustomValidity(message) { this.validityMessage=message; },
      reportValidity() { return !this.validityMessage; },
      contains: () => false, matches: query => query===':hover'&&hovered,
      showModal() { this.open = true; }, close() { this.open = false; this.closeCount++; },
    });
    return elements.get(selector);
  };
  const dots = Array.from({length:3},(_,index)=>element('banner-'+index));
  element('#carousel').querySelectorAll=()=>dots;
  const document = {
    documentElement: { lang: '', dataset: {} }, activeElement: null, hidden: false,
    querySelector(selector){
      if(selector==='meta[name="academic-customer-prefill"]')return marker;
      if(selector==='#carousel'&&(!carousel||!element('#main').innerHTML.includes('id="carousel"')))return null;
      return element(selector);
    },
    querySelectorAll: () => [], addEventListener(name, handler) { listeners.set(name, handler); },
  };
  const saved = new Map(savedApi ? [['zhixu-native-api', savedApi]] : []);
  const context = vm.createContext({
    document, navigator: { languages:['unsupported','zh-HK','en-US'] },
    window: { addEventListener(name, handler) { listeners.set(name,handler); }, scrollTo() {} },
    location, history: { state: null, replaceState(_state, _title, url) { hash = new URL(url,location.origin).hash; } },
    localStorage: { getItem: key => saved.get(key), setItem: (key, value) => saved.set(key, value) },
    URL, AbortController, TextEncoder, structuredClone, queueMicrotask,
    crypto: noRandomUUID ? { getRandomValues: values => values.fill(0xab) } : { randomUUID },
    matchMedia: query => query.includes('reduced-motion') ? motion : {matches: query.includes('max-width') ? mobile : true},
    Image: class {},
    FormData: class { constructor(target) { this.values = Object.entries(target.values ?? {}); } [Symbol.iterator]() { return this.values[Symbol.iterator](); } },
    setTimeout(fn, delay) { const timer = setTimeout(fn, delay); timers.set(timer,{fn,delay}); return timer; },
    clearTimeout(timer) { clearTimeout(timer); timers.delete(timer); },
    fetch(url, options) {
      if (String(url).startsWith('Assets/')) return Promise.resolve({ json: async () => structuredClone(resources[String(url).slice(7)]) });
      const response = deferred(); calls.push({ url: String(url), options, response }); return response.promise;
    },
  });
  // Only the evaluated test copy exposes state and omits automatic startup requests.
  const startup = 'render();refresh();';
  assert.ok(original.trimEnd().endsWith(startup), 'Update the fixture when the startup entry changes.');
  const source = preferences.replace(/^export /gm, '') + '\n'
    + orderChat.replace('export function createOrderChat', 'function createOrderChat') + '\n'
    + original.slice(0, original.lastIndexOf(startup)).replace(/^import .+ from '.+';$/gm, '')
    + '\nreturn {state, request, mutate, refresh, render, logout, modal, settings, orderCard, auth, submit: data => submit(data)};';
  const app = await vm.runInContext('(async () => {\n' + source + '\n})()', context, { filename: 'shop-test-copy.js' });
  if(!guest)Object.assign(app.state, { user: { id: 'buyer', name: 'Fixture' }, token: 'fixture-token', live: true, source: 'live', orders: [order()] });
  app.render();
  const wait = async count => {
    for (let i = 0; i < 1000; i++) { if (calls.length >= count) return; await new Promise(resolve => setImmediate(resolve)); }
    throw new Error('Missing request ' + count + ', received ' + calls.map(c => c.url).join(', '));
  };
  const respond = (index, body, status = 200) => calls[index].response.resolve({ status, ok: status >= 200 && status < 300, json: async () => body });
  const finishRefresh = async (start, orders, config={demo_mode:true}) => {
    await wait(start + 1); assert.ok(calls[start].url.endsWith('/shop-config')); respond(start, config);
    await wait(start + 2); assert.ok(calls[start + 1].url.endsWith('/banners')); respond(start + 1, { banners: [] });
    await wait(start + 3); assert.ok(calls[start + 2].url.endsWith('/products')); respond(start + 2, { products: [product] });
    if (orders) { await wait(start + 4); assert.ok(calls[start + 3].url.endsWith('/shop-orders')); respond(start + 3, { orders }); }
  };
  const carouselTimers = () => Array.from(timers.entries()).filter(([,item])=>item.delay===5000);
  const tickCarousel = () => {
    const pending=carouselTimers();
    assert.equal(pending.length,1);
    const [timer,{fn}]=pending[0];
    clearTimeout(timer);
    timers.delete(timer);
    fn();
  };
  return { app, saved, document, calls, wait, respond, finishRefresh, element, listeners, location, dots, carouselTimers, tickCarousel,
    setHover(value) { hovered=value; }, setReducedMotion(value) { motion.matches=value; listeners.get('motion-change')(); },
    dispose: () => { for (const timer of timers.keys()) clearTimeout(timer); } };
}

let passed = 0;
async function test(name, run, options) {
  const f = await fixture(options);
  try { await run(f); passed++; console.log('PASS ' + name); }
  finally { f.dispose(); }
}

await test('desktop toolbar changes language and theme without an API request or resetting the page', async f => {
  f.app.settings();
  assert.match(f.element('#dialog-content').innerHTML, /id="settings-preferences"/);
  f.element('#theme').onchange({target:{value:'glass'}});
  assert.equal(f.document.documentElement.dataset.theme, 'glass');
  assert.equal(f.saved.get('zhixu-native-theme'), 'glass');
  f.element('#language').onchange({target:{value:'system'}});
  assert.equal(f.document.documentElement.lang, 'zh-Hant');
  assert.equal(f.saved.get('zhixu-native-language'), 'system');
  f.element('#language').onchange({target:{value:'en'}});
  assert.equal(f.element('#settings')['aria-label'], 'Settings');
  assert.equal(f.app.state.theme, 'glass');
  assert.equal(f.location.hash, '#orders');
  assert.equal(f.calls.length, 0);
}, {mobile:false});

await test('mobile settings expose language and theme, including the selected values', async f => {
  f.app.settings();
  const html=f.element('#dialog-content').innerHTML;
  assert.match(html, /<select name="language">.*value="zh" selected/);
  assert.match(html, /<select name="theme">.*value="system" selected/);
  assert.match(html, /value="glass"/);
});

await test('only explicit debug mode from this deployment enables the report link', async f => {
  const slot=f.element('#debug-report');
  assert.equal(slot.hidden, true);
  for(const debug_mode of [true, false, 'true', undefined, true]){
    const start=f.calls.length;
    const refresh=f.app.refresh();
    await f.finishRefresh(start, null, {debug_mode, demo_mode:true});
    await refresh;
    assert.equal(slot.hidden, debug_mode!==true);
    assert.equal(slot.innerHTML.includes('./databases.html'), debug_mode===true);
  }
  const start=f.calls.length;
  const failed=f.app.refresh();
  await f.wait(start+1); f.respond(start, {}, 500);
  await f.wait(start+2); f.respond(start+1,{banners:[]});
  await f.wait(start+3); f.respond(start+2,{products:[product]});
  await failed;
  assert.equal(slot.innerHTML, '');
  f.app.state.api='https://other.test/api/v1';
  f.app.state.debugMode=true;
  f.app.render();
  assert.equal(slot.hidden, true);
}, {guest:true});

await test('write intent freezes before the request and rejects concurrent submission', async f => {
  const first = f.app.mutate('/shop-orders', createBody());
  await f.wait(1);
  assert.ok(f.app.state.pending?.key);
  assert.equal(f.app.state.pending.key, f.calls[0].options.headers['Idempotency-Key']);
  await assert.rejects(f.app.mutate('/shop-orders', createBody()), error => error.status === 409);
  assert.equal(f.calls.length, 1);
  f.respond(0, { order: order() }); await first;
  assert.equal(f.app.state.pending, null);
});

await test('unknown write keeps its original key and refuses a different intent', async f => {
  const body = createBody();
  const first = f.app.mutate('/shop-orders', body);
  await f.wait(1); f.calls[0].response.reject(new TypeError('Fixture timeout'));
  await assert.rejects(first);
  const key = f.app.state.pending.key;
  await assert.rejects(f.app.mutate('/shop-orders', { ...body, requirements: 'Different intent' }));
  assert.equal(f.calls.length, 1);
  const retry = f.app.mutate('/shop-orders', body);
  await f.wait(2); assert.equal(f.calls[1].options.headers['Idempotency-Key'], key);
  f.respond(1, { order: order() }); await retry;
  assert.equal(f.app.state.pending, null);
});

await test('a newer refresh wins even when an older refresh finishes last', async f => {
  const old = f.app.refresh(); await f.wait(1);
  const latest = f.app.refresh(); await f.finishRefresh(1, [order('latest', 3)]); await latest;
  f.respond(0, { demo_mode: false }); await old;
  assert.equal(f.app.state.orders[0].id, 'latest');
});

await test('a refresh started before a write cannot replace its confirmed order', async f => {
  const old = f.app.refresh(); await f.wait(1);
  const write = f.app.mutate('/shop-orders/order10/actions', { action: 'pay', expected_version: 1 }); await f.wait(2);
  f.respond(1, { order: order('order10', 2) }); await write;
  f.respond(0, { demo_mode: true }); await old;
  assert.equal(f.app.state.orders[0].version, 2);
});

await test('a refresh started during a write cannot apply an older order version', async f => {
  const write = f.app.mutate('/shop-orders/order10/actions', { action: 'pay', expected_version: 1 }); await f.wait(1);
  const reading = f.app.refresh();
  await f.wait(2); f.respond(1, { demo_mode: true });
  await f.wait(3); f.respond(2, { banners: [] });
  await f.wait(4); f.respond(3, { products: [product] });
  await f.wait(5); f.respond(0, { order: order('order10', 2) }); await write;
  f.respond(4, { orders: [order('order10', 1)] }); await reading;
  assert.equal(f.app.state.orders[0].version, 2);
});

await test('logout drops late writes without unlocking a newer session write', async f => {
  const old = f.app.mutate('/shop-orders', createBody()); const oldFailure = assert.rejects(old);
  await f.wait(1); f.app.logout();
  Object.assign(f.app.state, { user: { id: 'new-buyer', name: 'New fixture' }, token: 'new-token', live: true, source: 'live' });
  const current = f.app.mutate('/shop-orders', createBody()); await f.wait(2);
  f.respond(0, { order: order('old-account') }); await oldFailure;
  await assert.rejects(f.app.mutate('/shop-orders', createBody()), error => error.status === 409);
  f.respond(1, { order: order('new-account') }); await current;
  assert.equal(f.app.state.orders.length, 1); assert.equal(f.app.state.orders[0].id, 'new-account');
});

await test('saved loopback is migrated and new HTTP settings send no request', async f => {
  assert.equal(f.app.state.api, 'https://127.0.0.1:8180/api/v1');
  f.app.settings();
  await assert.rejects(f.app.submit({ api: 'http://next-fixture.test/api/v1', timeout: '1500', language: 'en', theme: 'dark' }), /HTTPS/);
  assert.equal(f.calls.length, 0);
  const read = f.app.request('/products');
  await f.wait(1);
  assert.equal(f.calls[0].url, 'https://127.0.0.1:8180/api/v1/products');
  f.respond(0, {});
  await read;
}, {savedApi: 'http://127.0.0.1:8180/api/v1'});

await test('changing the service ignores the old response and clears the old intent', async f => {
  const old = f.app.mutate('/shop-orders', createBody()); const oldFailure = assert.rejects(old);
  await f.wait(1); f.app.settings();
  const setting = f.app.submit({ api: 'https://next-fixture.test/api/v1', timeout: '1500', language: 'en', theme: 'dark' });
  await f.wait(2); assert.ok(f.calls[1].url.startsWith('https://next-fixture.test/'));
  f.respond(0, { order: order('old-service') }); await oldFailure;
  await f.finishRefresh(1); await setting;
  assert.equal(f.app.state.user, null); assert.equal(f.app.state.pending, null); assert.equal(f.app.state.orders.length, 0);
});

for (const fails of [false, true]) await test('a replaced form survives the old form ' + (fails ? 'failure' : 'success'), async f => {
  const oldResult = deferred();
  f.app.modal('buy', '', () => oldResult.promise);
  const submission = f.element('#form').onsubmit({ preventDefault() {}, target: { values: {} } });
  assert.equal(f.element('#submit').disabled, true);
  f.app.modal('settings', '', async () => true);
  assert.equal(f.element('#submit').disabled, false);
  if (fails) oldResult.reject(new Error('Old form error')); else oldResult.resolve(true);
  await submission;
  assert.equal(f.element('#modal').open, true); assert.equal(f.element('#modal').closeCount, 0);
  assert.equal(f.element('#form-error').textContent, ''); assert.equal(f.element('#submit').disabled, false);
});

await test('401 revokes the session even when its body is malformed JSON', async f => {
  const read = f.app.request('/shop-orders'); const failure = assert.rejects(read);
  await f.wait(1);
  f.calls[0].response.resolve({ status: 401, ok: false, json: async () => { throw new Error('Malformed fixture JSON'); } });
  await failure;
  assert.equal(f.app.state.user, null); assert.equal(f.app.state.token, ''); assert.equal(f.app.state.orders.length, 0); assert.equal(f.app.state.pending, null);
});

await test('an action rejects another order whose ID merely shares its prefix', async f => {
  const write = f.app.mutate('/shop-orders/order10/actions', { action: 'pay', expected_version: 1 });
  const failure = assert.rejects(write);
  await f.wait(1); f.respond(0, { order: order('order1', 2) }); await failure;
  assert.ok(f.app.state.pending); assert.equal(f.app.state.orders[0].id, 'order10');
});

await test('an action requires the server to confirm a version increase', async f => {
  const write = f.app.mutate('/shop-orders/order10/actions', { action: 'pay', expected_version: 1 });
  const failure = assert.rejects(write);
  await f.wait(1); f.respond(0, { order: order('order10', 1) }); await failure;
  assert.ok(f.app.state.pending); assert.equal(f.app.state.orders[0].version, 1);
});

await test('a new order confirms the product selected in the original request', async f => {
  const write = f.app.mutate('/shop-orders', createBody());
  const failure = assert.rejects(write);
  await f.wait(1);
  const wrongProduct = order(); wrongProduct.product_snapshot.id = 'another-product';
  f.respond(0, { order: wrongProduct }); await failure;
  assert.ok(f.app.state.pending);
});

await test('profile updates use PUT and keep the authenticated user ID', async f => {
  await f.listeners.get('click')({ target: { closest: () => ({ dataset: { action: 'profile' } }) } });
  const update = f.app.submit({ username: 'New fixture name' });
  await f.wait(1);
  assert.ok(f.calls[0].url.endsWith('/auth/profile'));
  assert.equal(f.calls[0].options.method, 'PUT');
  assert.equal(JSON.parse(f.calls[0].options.body).username, 'New fixture name');
  f.respond(0, { user: { id: 'buyer', name: 'New fixture name', username: 'New fixture name' } });
  await update;
  assert.equal(f.app.state.user.id, 'buyer'); assert.equal(f.app.state.user.name, 'New fixture name');
});

await test('a browser without crypto.randomUUID can submit a stable RFC 4122 v4 write key', async f => {
  const pending = f.app.mutate('/shop-orders', createBody());
  await f.wait(1);
  assert.match(f.calls[0].options.headers['Idempotency-Key'], /^web-shop-[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$/);
  f.respond(0, { order: order() });
  await pending;
}, {noRandomUUID: true});

await test('manual payment submitted replaces the awaiting-payment caption on the order card', async f => {
  const current = { ...order(), owner_id: 'buyer', payment_status: 'paid' };
  const card = f.app.orderCard(current);
  assert.match(card, /已付款 · 待确认/);
  assert.doesNotMatch(card, /<span>待付款<\/span>/);
});

async function clickAccountLink(f, page) {
  let prevented=false;
  await f.listeners.get('click')({
    button:0,
    target:{closest:selector=>selector.startsWith('nav ')?{hash:'#'+page}:null},
    preventDefault(){ prevented=true; },
  });
  assert.equal(prevented,true);
}

const pageTicket='a'.repeat(64);
const menuTicket='b'.repeat(64);
const prefillResponse={account:'customer',password:'fixture-only'};
const afterResponse=()=>new Promise(resolve=>setImmediate(resolve));
for(const menu of [false,true]){
  await test((menu?'menu':'page')+' ticket fills the buyer login only, without automatic login', async f=>{
    assert.equal(f.location.hash,menu?'':'#product/example');
    assert.equal(f.document.querySelector('meta[name="academic-customer-prefill"]'),null);
    assert.equal(f.calls.length,1);
    const {url,options}=f.calls[0];
    assert.equal(url,'https://fixture.test/api/v1/deployment/customer-prefill');
    assert.equal(options.headers.Authorization,'Bearer '+(menu?menuTicket:pageTicket));
    assert.equal(options.method,'POST');
    assert.equal(options.cache,'no-store');
    assert.equal(options.mode,'same-origin');
    assert.equal(options.redirect,'error');
    f.respond(0,prefillResponse);
    await afterResponse();
    assert.equal(f.element('#modal').open,false);
    f.app.auth();
    assert.equal(f.element('#form [name=account]').value,'customer');
    assert.equal(f.element('#form [name=password]').value,prefillResponse.password);
    assert.ok(!f.element('#dialog-content').innerHTML.includes(prefillResponse.password));
    assert.equal(f.calls.length,1);
    assert.equal(f.saved.size,0);
    assert.equal(f.app.state.user,null);
  },{guest:true,ticket:pageTicket,initialHash:menu?'#academic-customer='+menuTicket:'#product/example'});
}
for(const [caseName,options] of [
  ['no ticket',{}],['invalid menu ticket',{initialHash:'#academic-customer=broken',ticket:pageTicket}],
  ['different API',{ticket:pageTicket,savedApi:'https://elsewhere.test/api/v1'}],
  ['insecure origin',{ticket:pageTicket,protocol:'http:'}],
]){
  await test(caseName+' skips prefill and leaves a manual buyer login',async f=>{
    assert.equal(f.document.querySelector('meta[name="academic-customer-prefill"]'),null);
    assert.ok(!f.location.hash.startsWith('#academic-customer='));
    f.app.auth();
    assert.equal(f.calls.length,0);
    assert.equal(f.element('#form [name=account]').value,'');
    assert.equal(f.element('#form [name=password]').value,'');
  },{guest:true,...options});
}
for(const [caseName,body,status] of [
  ['wrong role',{...prefillResponse,account:'admin'},200],
  ['missing password',{account:'customer'},200],
  ['expired ticket',prefillResponse,404],
]){
  await test(caseName+' cannot populate a buyer login',async f=>{
    f.app.auth();
    f.respond(0,body,status);
    await afterResponse();
    assert.equal(f.element('#form [name=account]').value,'');
    assert.equal(f.element('#form [name=password]').value,'');
  },{guest:true,ticket:pageTicket});
}
await test('late prefill never replaces manual credentials',async f=>{
  f.app.auth();
  f.element('#form [name=account]').value='another';
  f.respond(0,prefillResponse);
  await afterResponse();
  assert.equal(f.element('#form [name=account]').value,'another');
  assert.equal(f.element('#form [name=password]').value,'');
},{guest:true,ticket:pageTicket});
await test('changing API invalidates a ticket even after returning to the same origin',async f=>{
  for(const api of ['https://elsewhere.test/api/v1','https://fixture.test/api/v1']){
    f.app.settings();
    const start=f.calls.length;
    const saving=f.app.submit({api,timeout:2500});
    await f.finishRefresh(start);
    await saving;
  }
  f.respond(0,prefillResponse);
  await afterResponse();
  f.app.auth();
  assert.equal(f.element('#form [name=account]').value,'');
  assert.equal(f.element('#form [name=password]').value,'');
},{guest:true,ticket:pageTicket});
for(const page of ['orders','mine']) await test(`guest ${page} opens login and resumes the requested page`, async f => {
  await clickAccountLink(f,page);
  assert.equal(f.location.hash,'#home');
  assert.equal(f.element('#modal').open,true);
  assert.doesNotMatch(f.element('#dialog-content').innerHTML,/<h2/);
  assert.match(f.element('#dialog-content').innerHTML,/data-auth="login" aria-pressed="true" id="dialog-title"/);
  assert.match(f.element('#dialog-content').innerHTML,/data-auth="register"/);
  const failed=f.element('#form').onsubmit({preventDefault(){},target:{values:{account:'customer',password:'demo-customer'}}});
  await f.wait(1);
  f.calls[0].response.resolve({status:401,ok:false,json:async()=>{throw new Error('Bad JSON');}});
  await failed;
  assert.equal(f.app.state.user,null);
  assert.equal(f.element('#modal').open,true);
  assert.notEqual(f.element('#form-error').textContent,'');
  f.app.auth('register');
  f.app.auth('forgotPassword');
  f.app.auth('login');
  const signingIn=f.element('#form').onsubmit({preventDefault(){},target:{values:{account:'fixture',password:'test-only'}}});
  await f.wait(2);
  f.respond(1,{user:{id:'buyer',name:'Fixture',role:'customer'},token:'fixture-token'});
  await signingIn;
  assert.equal(f.location.hash,'#'+page);
  assert.equal(f.element('#modal').open,false);
}, {guest:true});

await test('protected deep link opens login and cancel keeps the unauthenticated page public', async f => {
  assert.equal(f.location.hash,'#home');
  assert.equal(f.element('#modal').open,true);
  const signingIn=f.element('#form').onsubmit({preventDefault(){},target:{values:{account:'fixture',password:'test-only'}}});
  await f.wait(1);
  f.element('#close').onclick();
  f.respond(0,{user:{id:'buyer',name:'Fixture',role:'customer'},token:'fixture-token'});
  await signingIn;
  assert.equal(f.location.hash,'#home');
  assert.equal(f.app.state.user,null);
  assert.equal(f.element('#modal').open,false);
}, {guest:true,initialHash:'#mine'});

for (const [mode,purpose] of [['register','register'],['forgotPassword','reset_password']]) {
  await test(mode+' requires a valid email, with the code button guarded against duplicate and stale requests', async f => {
    f.app.auth(mode);
    const markup=f.element('#dialog-content').innerHTML;
    assert.match(markup,/class="email-row"><label>邮箱<input name="email" type="email" value="" required>/);
    assert.match(markup,/name="code".+required>/);
    const email=f.element('#form [name=email]');
    const code=f.element('#form [name=code]');
    const button=f.element('#form [data-code]');
    button.dataset.code=purpose;
    for (const value of ['','  ','a@b','a..b@example.test','a@.test','a@-host.test','a@host-.test','a@@example.test']) {
      email.value=value;
      email.oninput();
      assert.equal(button.disabled,true,value);
      await button.onclick();
    }
    assert.equal(f.calls.length,0);
    email.value='a+buyer@example.test';
    email.oninput();
    assert.equal(button.disabled,false);
    const pending=button.onclick();
    assert.equal(button.disabled,true);
    await button.onclick();
    assert.equal(f.calls.length,1);
    assert.deepEqual(JSON.parse(f.calls[0].options.body),{email:email.value,purpose});
    code.value='012345';
    email.value='a@';
    email.oninput();
    assert.equal(code.value,'');
    f.respond(0,{demo_code:'123456'});
    await pending;
    assert.equal(button.disabled,true);
    assert.equal(f.element('#form-error').textContent,'');
    const account={username:'buyer',password:'test-only',confirmPassword:'test-only'};
    await assert.rejects(f.app.submit(account),/邮箱地址/);
    await assert.rejects(f.app.submit({...account,email:'a@example.test'}),/六位邮箱验证码/);
    assert.equal(f.calls.length,1);
  },{guest:true});
}

await test('only the explicit debug server accepts four Unicode password characters', async f => {
  const account={email:'buyer@example.test',code:'012345',username:'buyer',password:'泉羽ab',confirmPassword:'泉羽ab'};
  f.app.auth('register',true);
  assert.match(f.element('#dialog-content').innerHTML,/密码至少8个字符/);
  await assert.rejects(f.app.submit(account),/密码至少8个字符/);
  assert.equal(f.calls.length,0);

  const configuration=f.app.refresh();
  await f.finishRefresh(0,null,{demo_mode:false,debug_mode:true});
  await configuration;
  assert.equal(f.element('#password-requirements').textContent,'密码至少4个字符，最多512字节');
  await assert.rejects(f.app.submit({...account,password:'泉羽a',confirmPassword:'泉羽a'}),/密码至少4个字符/);
  const register=f.app.submit(account);
  await f.wait(4);
  assert.match(f.calls[3].url,/\/auth\/register$/);
  assert.equal(JSON.parse(f.calls[3].options.body).password,account.password);
  f.respond(3,{});
  await register;
  assert.equal(f.element('#form [name=account]').value,'buyer');
  f.app.auth('forgotPassword');
  assert.match(f.element('#dialog-content').innerHTML,/密码至少4个字符/);
}, {guest:true});

await test('legacy configuration cannot disable registration or recovery codes', async f => {
  f.app.auth('register');
  const refresh=f.app.refresh();
  await f.finishRefresh(0,null,{registration_email_verification_required:false});
  await refresh;
  const fields={email:'buyer@example.test',username:'buyer',password:'test-only',confirmPassword:'test-only'};
  await assert.rejects(f.app.submit(fields),/六位邮箱验证码/);
  const register=f.app.submit({...fields,code:'012345'});
  await f.wait(4);
  assert.match(f.calls[3].url,/\/auth\/register$/);
  assert.deepEqual(JSON.parse(f.calls[3].options.body),{
    email:fields.email,username:fields.username,password:fields.password,confirm_password:fields.confirmPassword,code:'012345',
  });
  f.respond(3,{});
  await register;
  f.app.auth('forgotPassword');
  assert.match(f.element('#dialog-content').innerHTML,/data-code="reset_password"/);
  const recover=f.app.submit({...fields,code:'543210'});
  await f.wait(5);
  assert.match(f.calls[4].url,/\/auth\/reset-password$/);
  assert.equal(JSON.parse(f.calls[4].options.body).code,'543210');
  f.respond(4,{});
  await recover;
}, {guest:true});

for(const category of ['graduation','journal','editing']) {
  await test(category+' shares the same fallback on cards and details without replacing carousel art', async f => {
    const current=f.app.state.products.find(p=>p.category_id===category);
    f.app.state.products=[current];
    f.app.state.banners=[{id:'custom',image:'Assets/editing.png',title:'Custom'}];
    f.app.render();
    const home=f.element('#main').innerHTML;
    assert.ok(home.includes(`class="product-placeholder" data-symbol="${category}"`));
    assert.match(home,/class="banner-visual"><img [^>]*src="Assets\/editing\.png"/);
    f.location.hash='#product/'+current.id;
    f.app.render();
    assert.ok(f.element('#main').innerHTML.includes(`data-symbol="${category}"`));
    current.image='https://images.test/product.png';
    f.app.render();
    assert.ok(f.element('#main').innerHTML.includes('data-remote="https://images.test/product.png"'));
  }, {guest:true});
}

await test('home keeps the details CTA and rotates after rerender without a stale hover', async f => {
  const markup=f.element('#main').innerHTML;
  assert.doesNotMatch(markup,/<h2>学术商城<\/h2>/);
  assert.match(markup,/<a class="primary details-link" href="#product\/[^\"]+">查看详情<\/a>/);
  assert.equal(f.carouselTimers().length,1);
  f.tickCarousel();
  assert.equal(f.dots[1]['aria-pressed'],'true');
  f.setHover(true);
  f.element('#carousel').onmouseenter();
  assert.equal(f.carouselTimers().length,0);
  f.setHover(false);
  f.app.render(); // A rerender can discard the previous element without dispatching mouseleave.
  f.tickCarousel();
  assert.equal(f.dots[2]['aria-pressed'],'true');
  f.tickCarousel();
  assert.equal(f.dots[0]['aria-pressed'],'true');
  f.setReducedMotion(true);
  assert.equal(f.carouselTimers().length,0);
  f.setReducedMotion(false);
  assert.equal(f.carouselTimers().length,1);
  f.app.state.banners=[{id:'only',image:'Assets/journal.png',title:'Only'}];
  f.app.render();
  assert.match(f.element('#main').innerHTML,/id="carousel"/);
  assert.doesNotMatch(f.element('#main').innerHTML,/data-banner=/);
  assert.equal(f.carouselTimers().length,0);
  f.app.state.banners=[];
  f.app.render();
  assert.doesNotMatch(f.element('#main').innerHTML,/id="carousel"/);
  assert.equal(f.carouselTimers().length,0);
}, {guest:true,carousel:true});

console.log(`PASS ${passed} Web regression scenarios; no network or persistent browser state used.`);
