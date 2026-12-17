// Created by Jobs on 2026年12月17日，星期四.
// Only run against an isolated local Debug shop and its disposable JobsIM instance.
const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const path = require('node:path');
const { chromium, request } = require(process.env.JOBSIM_PLAYWRIGHT_MODULE || 'playwright');

async function exercise(browser, api) {
  const origin = new URL(process.env.ACADEMIC_TEST_ORIGIN);
  assert.equal(origin.hostname, '127.0.0.1');
  assert.equal(origin.protocol, 'https:');
  const base = origin.origin + '/api/v1';
  const errors = [];
  const output = process.env.STOREFRONT_SCREENSHOTS;
  const shot = (page, name) => output && page.screenshot({path:path.join(output, name+'.png')});
  async function post(route, data, token, reject = false) {
    const res = await api.post(base+route, {data, maxRedirects:0, headers:{
      ...(token ? {Authorization:'Bearer '+token} : {}), 'Idempotency-Key':randomUUID(),
    }});
    if (reject) return assert.ok([400,403,409,422].includes(res.status()), route+' should reject');
    const answer = await res.json();
    assert.ok(res.ok(), route+' '+res.status()+' '+(answer.error?.message || ''));
    return answer;
  }
  const cfg = await (await api.get(base+'/shop-config', {maxRedirects:0})).json();
  assert.ok(cfg.debug_mode && cfg.mentoring_enabled && cfg.jobsim_enabled && !cfg.demo_mode);
  const {token} = await post('/auth/login',{account:'admin',password:process.env.ACADEMIC_TEST_ADMIN});
  async function login(account, hash) {
    const p = await browser.newPage({ignoreHTTPSErrors:true,locale:'zh-CN',viewport:{width:1152,height:810}});
    p.setDefaultTimeout(12000);
    p.on('pageerror', err=>errors.push(err.message));
    await p.goto(origin.origin+'/client/#'+hash);
    if (!hash.startsWith('orders/')) await p.locator('#account').click();
    await p.locator('[name=account]').fill(account);
    await p.locator('[name=password]').fill(process.env.ACADEMIC_TEST_BUYER);
    await p.locator('#submit').click();
    await p.locator('#modal').waitFor({state:'hidden'});
    return p;
  }
  const buyer = await login('customer','product/graduation-mentoring');
  await buyer.locator('.price').filter({hasText:'9.90'}).waitFor();
  assert.equal(await buyer.locator('.guide-steps li').count(),8);
  await buyer.setViewportSize({width:320,height:720});
  assert.ok(await buyer.evaluate(()=>document.body.scrollWidth<=innerWidth));
  await shot(buyer,'guide-320');
  await buyer.setViewportSize({width:1152,height:810});
  await buyer.locator('[data-buy]').click();
  await buyer.locator('[name=contact]').fill('JobsIM');
  await buyer.locator('[name=requirements]').fill('毕业论文结构与选题');
  await buyer.locator('[name=deliveryRequirements]').fill('周末下午方便');
  await buyer.locator('#submit').click();
  await buyer.locator('[data-pay]').waitFor();
  const id = await buyer.locator('[data-pay]').getAttribute('data-pay');
  const route = '/shop-orders/'+id+'/actions';
  const dispatch = {action:'send_teacher',teacher_id:'customer2',trial_minutes:16,voice_enabled:true};
  await post(route,{...dispatch,expected_version:1},token,true);
  const proof = async () => {
    await buyer.locator('[data-pay]').click();
    await buyer.locator('#manual-qr').waitFor();
    await buyer.locator('#submit').click();
    await buyer.locator('.composer input[type=file]').setInputFiles(path.resolve(__dirname,'../../../../代码/项目代码/前端/PC端/Web/Assets/icon.png'));
    await buyer.locator('.composer .send').click();
    const res = buyer.waitForResponse(r=>r.url().endsWith(route));
    await buyer.locator('[data-payment-action=mark_paid]').click();
    const {order}=await (await res).json();
    assert.equal(order.payment_status,'paid');
    if(order.course.stage==='trial_payment')assert.equal(await buyer.locator('[data-mentor]').count(),0);
    return order;
  };
  let order = await proof();
  const admin = async (action,extra={})=>{
    ({order}=await post(route,{action,expected_version:order.version,...extra},token));
  };
  await post(route,{...dispatch,expected_version:order.version},token,true);
  await admin('confirm_received');
  assert.ok(order.can_send_teacher);
  assert.equal(typeof order.is_new_paid,'boolean');
  await post(route,{...dispatch,trial_minutes:14,expected_version:order.version},token,true);
  await admin('send_teacher',dispatch);
  assert.equal(order.course.trial_minutes,16);
  assert.ok(order.course.jobsim_number);
  await buyer.locator('.order-heading button').click();
  await buyer.locator('[data-mentor]').waitFor();
  assert.ok((await buyer.locator('[data-mentor]').textContent()).includes(order.course.jobsim_number));
  await buyer.locator('[data-mentor]').click();
  const tutor = await login('customer2','orders/'+id);
  await tutor.locator('[data-mentor]').click();
  await tutor.locator('.voice-start').waitFor();
  await buyer.locator('.voice-start').click();
  await tutor.locator('.voice-start').filter({hasText:'接听'}).click();
  for(const p of [buyer,tutor]){
    await p.locator('.voice').filter({hasText:/15:5\d|16:00/}).waitFor();
    assert.equal(await p.locator('[data-payment-action]').count(),0);
  }
  await shot(buyer,'trial');
  await buyer.locator('.voice-stop').click();
  const submitAction = async (p,action) => {
    await p.locator('[data-command='+action+']').click();
    if(action==='confirm_duration')await p.locator('[name=minutes]').fill('60');
    const res=p.waitForResponse(r=>r.url().endsWith(route));
    await p.locator('#submit').click();
    const response=await res;
    assert.ok(response.ok(),action);
    order=(await response.json()).order;
  };
  await submitAction(buyer,'accept_trial');
  await tutor.locator('.order-heading button').click();
  await submitAction(tutor,'confirm_duration');
  assert.equal(order.course.lesson_minutes,60);
  assert.equal(order.course.stage,'awaiting_quote');
  await admin('quote_course',{amount_minor:15000});
  await buyer.locator('.order-heading button').click();
  await buyer.locator('[data-pay]').waitFor();
  assert.equal(await buyer.locator('.price').textContent(),'¥150.00');
  await shot(buyer,'quote');
  order=await proof();
  assert.equal(order.course.stage,'course_payment');
  await admin('confirm_received');
  assert.equal(order.course.stage,'course_confirmed');
  await admin('start');
  await admin('deliver',{text:'已完成 60 分钟课程'});
  assert.ok(Date.parse(order.course.settlement_due_at)>Date.parse(order.delivered_at));
  await admin('record_follow_up');
  await admin('record_teacher_settlement',{amount_minor:8000,text:'fixture-'+randomUUID()});
  assert.ok(order.course.teacher_settled_at && order.course.followed_up_at);
  await buyer.locator('.order-heading button').click();
  await submitAction(buyer,'accept');
  await buyer.locator('[data-review]').click();
  await buyer.locator('#modal [name=text]').fill('课时已确认');
  const reviewed=buyer.waitForResponse(r=>r.url().endsWith(route));
  await buyer.locator('#submit').click();
  const final=(await (await reviewed).json()).order;
  assert.equal(final.status,'completed');
  assert.ok(!JSON.stringify(final).includes('fixture-'));
  assert.deepEqual(errors,[]);
  console.log('PASS guide, purchase, proof, receipt, 16-minute voice setup, duration, quote, course, settlement, review');
}
(async()=>{
  const browser = await chromium.launch({executablePath:process.env.BROWSER_EXECUTABLE,
    args:['--use-fake-ui-for-media-stream','--use-fake-device-for-media-stream','--disable-background-timer-throttling']});
  const api = await request.newContext({ignoreHTTPSErrors:true});
  try { await exercise(browser,api); }
  finally { await browser.close(); await api.dispose(); }
})().catch(e=>{console.error(e);process.exitCode=1;});
