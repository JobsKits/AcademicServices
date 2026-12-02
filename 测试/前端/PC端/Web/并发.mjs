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

async function fixture({noRandomUUID = false, savedApi, guest = false, initialHash = guest ? '#home' : '#orders', carousel = false} = {}) {
  const elements = new Map();
  const listeners = new Map();
  const timers = new Map();
  const calls = [];
  let hash = initialHash;
  let hovered = false;
  const location = { protocol: 'https:', origin: 'https://fixture.test',
    get hash() { return hash; }, set hash(value) { hash=value.startsWith('#')?value:'#'+value; } };
  const motion = { matches: !carousel, addEventListener(name, handler) { listeners.set('motion-'+name, handler); } };
  const element = selector => {
    if (!elements.has(selector)) elements.set(selector, {
      dataset: {}, files: [], value: '', open: false, disabled: false, hidden: true, textContent: '', innerHTML: '', closeCount: 0,
      querySelector: sub => element(selector+' '+sub), querySelectorAll: () => [],
      setAttribute(name, value) { this[name]=value; }, addEventListener() {},
      contains: () => false, matches: query => query===':hover'&&hovered,
      showModal() { this.open = true; }, close() { this.open = false; this.closeCount++; },
    });
    return elements.get(selector);
  };
  const dots = Array.from({length:3},(_,index)=>element('banner-'+index));
  element('#carousel').querySelectorAll=()=>dots;
  const document = {
    documentElement: { lang: '', dataset: {} }, activeElement: null, hidden: false,
    querySelector: selector => selector==='#carousel'&&(!carousel||!element('#main').innerHTML.includes('id="carousel"'))?null:element(selector),
    querySelectorAll: () => [], addEventListener(name, handler) { listeners.set(name, handler); },
  };
  const saved = new Map(savedApi ? [['zhixu-native-api', savedApi]] : []);
  const context = vm.createContext({
    document, window: { addEventListener() {}, scrollTo() {} },
    location, history: { state: null, replaceState(_state, _title, url) { location.hash = url; } },
    localStorage: { getItem: key => saved.get(key), setItem: (key, value) => saved.set(key, value) },
    URL, AbortController, TextEncoder, structuredClone, queueMicrotask,
    crypto: noRandomUUID ? { getRandomValues: values => values.fill(0xab) } : { randomUUID },
    matchMedia: query => query.includes('reduced-motion')?motion:{matches:true},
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
  const source = orderChat.replace('export function createOrderChat', 'function createOrderChat') + '\n'
    + original.slice(0, original.lastIndexOf(startup)).replace("import { createOrderChat } from './order-chat.js';", '')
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
  return { app, calls, wait, respond, finishRefresh, element, listeners, location, dots, carouselTimers, tickCarousel,
    setHover(value) { hovered=value; }, setReducedMotion(value) { motion.matches=value; listeners.get('motion-change')(); },
    dispose: () => { for (const timer of timers.keys()) clearTimeout(timer); } };
}

let passed = 0;
async function test(name, run, options) {
  const f = await fixture(options);
  try { await run(f); passed++; console.log('PASS ' + name); }
  finally { f.dispose(); }
}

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

for(const page of ['orders','mine']) await test(`guest ${page} opens login and resumes the requested page`, async f => {
  await clickAccountLink(f,page);
  assert.equal(f.location.hash,'#home');
  assert.equal(f.element('#modal').open,true);
  assert.match(f.element('#dialog-content').innerHTML,/<h2>登录<\/h2>/);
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

await test('blank email skips verification, while entering and clearing an email updates the form', async f => {
  f.app.auth('register');
  const markup=f.element('#dialog-content').innerHTML;
  assert.match(markup,/邮箱（选填）<input name="email" type="email" value="" >/);
  assert.match(markup,/id="registration-code" hidden disabled>/);
  const email=f.element('#form [name=email]');
  const fields=f.element('#registration-code');
  email.value='buyer@example.test';
  email.oninput();
  assert.equal(fields.hidden,false);
  assert.equal(fields.disabled,false);

  const account={email:email.value,username:'buyer',password:'test-only',confirmPassword:'test-only',code:'123456'};
  const verified=f.app.submit(account);
  await f.wait(1);
  assert.equal(JSON.parse(f.calls[0].options.body).code,'123456');
  f.respond(0,{});
  await verified;

  f.app.auth('register');
  f.element('#registration-code [name=code]').value=account.code;
  email.value='  ';
  email.oninput();
  assert.equal(fields.hidden,true);
  assert.equal(fields.disabled,true);
  assert.equal(f.element('#registration-code [name=code]').value,'');
  const withoutEmail=f.app.submit({...account,email:email.value});
  await f.wait(2);
  assert.deepEqual(JSON.parse(f.calls[1].options.body),{
    username:account.username,password:account.password,confirm_password:account.confirmPassword,
  });
  f.respond(1,{});
  await withoutEmail;
}, {guest:true});

await test('only the explicit debug server accepts four Unicode password characters', async f => {
  const account={email:'',username:'buyer',password:'泉羽ab',confirmPassword:'泉羽ab'};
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

await test('registration respects the server policy while recovery still submits a code', async f => {
  f.app.auth('register');
  const email=f.element('#form [name=email]');
  email.value='buyer@example.test';
  email.oninput();
  assert.equal(f.element('#registration-code').disabled,false);
  const refresh=f.app.refresh();
  await f.finishRefresh(0,null,{registration_email_verification_required:false});
  await refresh;
  assert.equal(f.element('#registration-code').hidden,true);
  assert.equal(f.element('#registration-code').disabled,true);
  const fields={email:'buyer@example.test',username:'buyer',password:'test-only',confirmPassword:'test-only'};
  const register=f.app.submit({...fields,code:'former-value'});
  await f.wait(4);
  assert.match(f.calls[3].url,/\/auth\/register$/);
  assert.deepEqual(JSON.parse(f.calls[3].options.body),{
    email:fields.email,username:fields.username,password:fields.password,confirm_password:fields.confirmPassword,
  });
  f.respond(3,{});
  await register;
  f.app.auth('forgotPassword');
  assert.match(f.element('#dialog-content').innerHTML,/data-code="reset_password"/);
  const recover=f.app.submit({...fields,code:'fixture-code'});
  await f.wait(5);
  assert.match(f.calls[4].url,/\/auth\/reset-password$/);
  assert.equal(JSON.parse(f.calls[4].options.body).code,'fixture-code');
  f.respond(4,{});
  await recover;
  const legacy=f.app.refresh();
  await f.finishRefresh(5);
  await legacy;
  assert.equal(f.app.state.registrationEmailVerificationRequired,true);
  f.app.auth('register');
  email.oninput();
  assert.equal(f.element('#registration-code').disabled,false);
}, {guest:true});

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
