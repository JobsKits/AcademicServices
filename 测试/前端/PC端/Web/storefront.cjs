// Created by Jobs on 2026年12月14日，星期一.
// Exercise real Web + JobsIMKits sources in an isolated browser. No service or real account is used.
const assert = require('node:assert/strict');
const { chromium } = require(process.env.JOBSIM_PLAYWRIGHT_MODULE || 'playwright');
const fs = require('node:fs'),
  path = require('node:path');
const web = path.resolve(__dirname, '../../../../代码/项目代码/前端/PC端/Web');
const kitRoot = process.argv[2] || path.resolve(__dirname, '../../../../../JobsIM/JobsIMKits');
const kit = path.resolve(kitRoot, 'Web/JobsIMHostChat.js');
const manifest = JSON.parse(fs.readFileSync(path.join(kitRoot, 'jobsim-kits.json'), 'utf8'));
assert.equal(
  require('node:crypto').createHash('sha256').update(fs.readFileSync(kit)).digest('hex'),
  manifest.webSHA256,
);
const output = process.env.STOREFRONT_SCREENSHOTS;
if (output) fs.mkdirSync(output, { recursive: true });
const types = {
  '.png': 'image/png',
  '.css': 'text/css',
  '.js': 'text/javascript',
  '.html': 'text/html',
  '.json': 'application/json',
  '.svg': 'image/svg+xml',
  '.ttf': 'font/ttf',
};
const image = fs.readFileSync(web + '/Assets/icon.png');
async function run(browser) {
  const ctx = await browser.newContext({ viewport: { width: 1366, height: 860 }, colorScheme: 'dark' });
  const page = await ctx.newPage();
  page.setDefaultTimeout(3500);
  const seed = JSON.parse(fs.readFileSync(web + '/Assets/products.json'));
  const categories = ['graduation', 'journal', 'editing'];
  const products = categories.map(category => seed.find(p => p.category_id === category));
  products.push(
    { ...products[0], id: 'photo', image: '/custom/product.png' },
    { ...products[1], id: 'unreadable', image: '/custom/broken.png' },
  );
  const messages = [{ id: 'msg-1', own: false, senderName: 'debug_1', text: '您好，请问有什么需要帮助的？' }];
  const pageTicket='a'.repeat(64);
  const menuTicket='b'.repeat(64);
  const samplePassword='sample-for-test';
  const prefillRequests=[];
  let releasePrefill;
  const holdMenu=new Promise(resolve=>{releasePrefill=resolve;});
  let submitted=0;
  const actions = [],
    emails = [],
    errors = [];
  page.on('pageerror', (e) => {
    errors.push(e.message);
    console.error(e.stack);
  });
  page.on('console', (msg) => {
    if (msg.type() === 'error') console.log('console', msg.text().slice(0, 100));
  });
  const intercept = async (route) => {
    const req = route.request(),
      url = new URL(req.url());
    assert.equal(url.hostname, 'shop.test');
    const p = url.pathname;
    const reply = (json) => route.fulfill({ json });
    if(p==='/client/'){
      const body=fs.readFileSync(path.join(web,'index.html'),'utf8')
        .replace('<script',`<meta name="academic-customer-prefill" content="${pageTicket}"><script`);
      return route.fulfill({contentType:'text/html',body});
    }
    if(p==='/api/v1/deployment/customer-prefill'){
      const auth=req.headers().authorization;
      prefillRequests.push(auth);
      assert.equal(req.method(),'POST');
      assert.equal((await req.allHeaders()).origin,url.origin);
      if(auth==='Bearer '+menuTicket)await holdMenu;
      return reply({account:'customer',password:samplePassword});
    }
    if (p.startsWith('/client/') || p.endsWith('/widget.js')) {
      const file = p.endsWith('/widget.js')
        ? kit
        : path.join(web, p.slice('/client/'.length) || 'index.html');
      return route.fulfill({ contentType: types[path.extname(file)], body: fs.readFileSync(file) });
    }
    if (p.endsWith('/shop-config'))
      return reply({ demo_mode: false, debug_mode: true, jobsim_enabled: true });
    if (p.endsWith('/banners'))
      return reply({ banners: [{ image: 'Assets/graduation.png', id: 'b1', title: '毕业论文' }] });
    if (p.endsWith('/products')) return reply({ products });
    if (p === '/custom/product.png') return route.fulfill({ body: image, contentType: 'image/png' });
    if (p === '/custom/broken.png') return route.fulfill({ body: 'invalid', contentType: 'image/png' });
    if (p.endsWith('/shop-orders')) return reply({ orders: [] });
    if (p.endsWith('/auth/email-code')) {
      emails.push(req.postDataJSON());
      return reply({});
    }
    if (p.endsWith('/auth/register') || p.endsWith('/auth/reset-password')) {
      assert.equal(req.postDataJSON().password,'separate');
      return reply({});
    }
    if (p.endsWith('/auth/login')) {
      submitted++;
      return reply({
        token: 'mock',
        user: { username: 'JobsMe', name: 'JobsMe', id: 'abc', role: 'customer' },
      });
    }
    if (p.endsWith('/jobsim/chat')) {
      const data = req.postDataJSON();
      actions.push(data);
      if (data.action === 'open') return reply({ conversation_id: '172' });
      if (data.action === 'messages') return reply({ messages });
      if (data.action === 'image') return route.fulfill({ body: image, contentType: 'image/png' });
      if (data.action === 'send_image') {
        messages.push({ id: 'msg-2', own: true, senderName: 'debug_2', image: true, text: data.text });
        return reply({ id: 'msg-2' });
      }
    }
    throw Error('Unknown ' + p);
  };
  await ctx.route('**/*', intercept);
  const shot = async (name) => {
    if (!output) return;
    await page.evaluate(() => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve))));
    await page.screenshot({ path: path.join(output, name + '.png') });
  };
  const size = async (width, height = 844) => {
    await page.setViewportSize({ width, height });
    await page.waitForFunction((w) => innerWidth === w, width);
  };
  const el = (s) => page.locator(s);
  const click = (s) => el(s).click();
  const check = async () =>
    assert.deepEqual(
      await page.evaluate(() => [
        document.documentElement.scrollWidth > innerWidth,
        document.querySelector('dialog').scrollWidth > document.querySelector('dialog').clientWidth,
      ]),
      [false, false],
    );
  await page.goto('https://shop.test/client/');
  const launcher = el('.launcher');
  await launcher.waitFor();
  assert.equal(await el('meta[name="academic-customer-prefill"]').count(),0);
  assert.ok(await el('#modal').isHidden());
  assert.deepEqual(prefillRequests,['Bearer '+pageTicket]);
  const account=el('#form [name=account]');
  const secret=el('#form [name=password]');
  const checkLogin=async()=>{
    assert.equal(await account.inputValue(),'customer');
    assert.equal(await secret.inputValue(),samplePassword);
    assert.equal(await secret.getAttribute('type'),'password');
    assert.equal(await el('#dialog-title').getAttribute('data-auth'),'login');
    assert.equal(await el('#modal h2').count(),0);
    assert.equal(await el('#submit').textContent(),'登录');
    assert.equal(await el('#form').evaluate(form=>form.querySelector('input[name=password]').defaultValue),'');
    assert.equal(submitted,0);
  };
  await el('#theme').selectOption('light');
  await click('#account');
  await checkLogin();
  await shot('login');
  await size(390);
  await check();
  await shot('login-phone');
  await size(1366);
  const toggle='[data-secret=toggle]';
  const clear='[data-secret=clear]';
  await click(toggle);
  assert.equal(await secret.getAttribute('type'),'text');
  assert.equal(await el(toggle).getAttribute('aria-label'),'隐藏密码');
  await click(clear);
  assert.equal(await secret.getAttribute('type'),'password');
  assert.equal(await secret.inputValue(),'');
  assert.ok(await el(toggle).isHidden());
  assert.ok(await el(clear).isHidden());
  await secret.fill('separate');
  await click('[data-auth=forgotPassword]');
  assert.equal(await el('#submit').textContent(),'重置密码');
  assert.equal(await el('[name=email]').inputValue(),'');
  assert.equal(await secret.inputValue(),'');
  assert.equal(await el('[name=confirmPassword]').inputValue(),'');
  await shot('recover');
  await size(390);
  await shot('recover-phone');
  await size(1366);
  await click('[data-auth=register]');
  assert.equal(await el('#submit').textContent(),'注册');
  assert.equal(await el('[name=username]').inputValue(),'');
  assert.equal(await secret.inputValue(),'');
  await page.mouse.move(0,0);
  await shot('register');
  await size(390);
  await shot('register-phone');
  await size(1366);
  await secret.fill('separate');
  const confirmation=el('[name=confirmPassword]');
  await confirmation.fill('other');
  await el(toggle).last().click();
  assert.equal(await confirmation.getAttribute('type'),'text');
  assert.equal(await secret.getAttribute('type'),'password');
  await el(clear).last().click();
  assert.equal(await confirmation.inputValue(),'');
  assert.equal(await secret.inputValue(),'separate');
  await confirmation.fill('separate');
  await el('[name=email]').fill('other@example.test');
  await el('[name=code]').fill('012345');
  await el('[name=username]').fill('new-user');
  await click('#submit');
  await account.waitFor();
  assert.equal(await account.inputValue(),'new-user');
  assert.equal(await secret.inputValue(),'');
  await click('[data-auth=forgotPassword]');
  await el('[name=email]').fill('other@example.test');
  await el('[name=code]').fill('012345');
  await secret.fill('separate');
  await confirmation.fill('separate');
  await click('#submit');
  await account.waitFor();
  assert.equal(await account.inputValue(),'other@example.test');
  assert.equal(await secret.inputValue(),'');
  await click('[data-auth=register]');
  await click('[data-auth=login]');
  await checkLogin();
  await account.fill('different');
  await click('#close');
  await secret.waitFor({state:'detached'});
  await click('#account');
  await checkLogin();
  await page.keyboard.press('Escape');
  await secret.waitFor({state:'detached'});
  assert.deepEqual(prefillRequests,['Bearer '+pageTicket]);
  const stored=await page.evaluate(()=>JSON.stringify([localStorage,sessionStorage]));
  assert.ok(!stored.includes(samplePassword)&&!stored.includes(pageTicket));
  const color = () =>
    page.evaluate(() => getComputedStyle(document.documentElement).getPropertyValue('--bg'));
  await el('#theme').selectOption('dark');
  const dark = await color();
  await el('#theme').selectOption('glass');
  assert.notEqual(await color(), dark);
  assert.equal((await launcher.boundingBox()).width, 48);
  await launcher.hover();
  await page.waitForFunction(
    () => document.querySelector('#jobsim-host>div').shadowRoot.querySelector('.launcher').offsetWidth > 105,
  );
  assert.ok((await launcher.boundingBox()).width > 105);
  await launcher.evaluate((e) => Promise.all(e.getAnimations({ subtree: true }).map((a) => a.finished)));
  await shot('home');
  await launcher.click();
  await el('#modal[open]').waitFor();
  assert.equal(await el('.panel').count(), 0);
  assert.equal(actions.length, 0);
  await click('[data-auth=register]');
  const mail = el('input[name=email]'),
    button = el('[data-code]');
  for (const email of ['', 'a@b', 'x@-bad.test', 'a..b@school.test']) {
    await mail.fill(email);
    assert.ok(await button.isDisabled());
  }
  await mail.fill('jobs@school.test');
  assert.ok(await button.isEnabled());
  await button.click();
  await el('#form-error').waitFor();
  assert.deepEqual(emails, [{ purpose: 'register', email: 'jobs@school.test' }]);
  await el('input[name=username]').fill('JobsMe');
  await mail.fill('buyer@school.test');
  await el('input[name=code]').fill('012345');
  await shot('desktop');
  for (const width of [320, 390, 760, 761, 1024, 1440]) {
    await size(width);
    await check();
    assert.equal(await el('input[name=code]').inputValue(), '012345');
    assert.ok(await el('input[name=code]').evaluate((x) => document.activeElement === x));
    const mailBox = await mail.boundingBox(),
      sendBox = await button.boundingBox();
    assert.ok(sendBox.x > mailBox.x + mailBox.width - 1 && Math.abs(sendBox.y - mailBox.y) < 2);
    if (width === 390) await shot('phone');
    assert.equal(await el('#language').isVisible(), width > 760);
  }
  await click('[data-auth=forgotPassword]');
  await mail.fill('buyer@school.test');
  assert.ok(await button.isEnabled());
  await button.click();
  await el('#form-error').waitFor();
  assert.equal(emails.at(-1).purpose, 'reset_password');
  await click('[data-auth=login]');
  await el('input[name=account]').fill('JobsMe');
  await el('input[name=password]').fill('fixture');
  await click('#submit');
  await el('.composer textarea').waitFor();
  await el('.caption').first().waitFor();
  assert.equal(await el('.caption').first().textContent(), '客服');
  await el('.composer input[type=file]').setInputFiles({
    name: 'icon.png',
    mimeType: 'image/png',
    buffer: image,
  });
  await el('.composer textarea').fill('请问还有名额吗？');
  await size(390);
  assert.equal(await el('.composer textarea').inputValue(), '请问还有名额吗？');
  assert.equal(await el('.composer input[type=file]').evaluate((x) => x.files.length), 0);
  assert.ok(await el('.file').isVisible());
  const historyImage = page.waitForResponse(
    (response) =>
      response.url().endsWith('/jobsim/chat') && response.request().postDataJSON().action === 'image',
  );
  await click('.send');
  await historyImage;
  await page.waitForFunction(
    () => document.querySelector('#jobsim-host>div').shadowRoot.querySelector('.own img')?.naturalWidth > 0,
  );
  assert.equal(actions.filter((a) => a.action === 'send_image').length, 1);
  assert.equal(actions.find((a) => a.action === 'send_image').text, '请问还有名额吗？');
  assert.equal(actions.filter((a) => a.action === 'send_text').length, 0);
  assert.equal(actions.filter((a) => a.action === 'image').length, 1);
  assert.equal(await el('.message.own').count(), 1);
  assert.equal(await el('.message.own img').count(), 1);
  assert.match(await el('.message.own').textContent(), /JobsMe请问还有名额吗？/);
  assert.equal(await el('.composer textarea').inputValue(), '');
  await shot('phone-chat');
  await size(1366);
  await shot('desktop-chat');
  await click('.panel .close');
  await click('#settings');
  assert.ok(await el('#settings-preferences').isHidden());
  await el('[name=timeout]').fill('4567');
  await size(390);
  assert.ok(await el('#settings-preferences').isVisible());
  const api = await el('[name=api]').boundingBox();
  const theme = await el('[name=theme]').boundingBox();
  assert.ok(api.y > theme.y && api.width === theme.width);
  await check();
  await shot('settings-phone');
  await el('[name=theme]').selectOption('light');
  await size(1024);
  await size(390);
  assert.equal(await el('[name=theme]').inputValue(), 'light');
  assert.equal(await el('[name=timeout]').inputValue(), '4567');
  await click('#close');
  await size(1280);
  await click('.details-link >> nth=0');
  await click('[data-buy]');
  await check();
  const title = await el('#dialog-title').boundingBox();
  const contact = await el('[name=contact]').boundingBox();
  assert.ok(title.y < contact.y);
  await shot('buy');
  await size(320);
  await check();
  const submit = await el('#submit').boundingBox();
  assert.ok(submit.y + submit.height <= 844);
  await shot('buy-phone');
  await click('#close');
  await size(1280);
  await page.emulateMedia({ colorScheme: 'light' });
  await click('[href="#home"] >> nth=0');
  await el('.details-link').first().waitFor();
  await shot('light');
  const paths = new Set();
  for (const category of categories) {
    const symbol = el(`.card [data-symbol="${category}"] svg path`).first();
    const path = await symbol.getAttribute('d');
    paths.add(path);
    await click(`.card:has([data-symbol="${category}"]) .details-link >> nth=0`);
    assert.equal(await el(`.detail [data-symbol="${category}"] svg path`).getAttribute('d'), path);
    await shot('detail-' + category);
    await click('.detail [href="#home"]');
  }
  assert.equal(paths.size, 3);
  await el('.card img[src$="/custom/product.png"]').waitFor();
  await click('[href="#product/photo"]');
  await el('.detail img[src$="/custom/product.png"]').waitFor();
  assert.equal(await el('.detail .product-placeholder').count(), 0);
  await click('.detail [href="#home"]');
  await click('[href="#product/unreadable"]');
  await el('.detail [data-symbol="journal"]').waitFor();
  await click('.detail [href="#home"]');
  await el('.banner-visual img[src="Assets/graduation.png"]').waitFor();
  await size(390);
  await el('.grid').scrollIntoViewIfNeeded();
  await shot('product-phone');
  await size(1280);
  await click('#account');
  await click('[data-action=profile]');
  await el('[name=avatar]').setInputFiles({ name: 'avatar.png', mimeType: 'image/png', buffer: image });
  await size(390);
  assert.equal(await el('[name=avatar]').evaluate((x) => x.files[0].name), 'avatar.png');
  await check();
  await click('#close');
  await size(970);
  await click('[href="#home"] >> nth=0');
  await click('#account');
  await click('[data-action=logout]');
  const languages = await el('#language option').evaluateAll(options => options.map(o => o.value));
  for (const language of languages.filter(code => code !== 'system')) {
    await size(761);
    await el('#language').selectOption(language);
    await click('#account');
    await click('[data-auth=register]');
    await check();
    await size(320);
    await check();
    await click('#close');
  }
  await page.goto('https://shop.test/client/#contact');
  await el('#modal[open]').waitFor();
  assert.equal(await el('.panel').count(), 0);
  assert.equal(await page.evaluate(() => location.hash), '#home');
  const touch = await browser.newPage({
    viewport: { width: 390, height: 844 },
    isMobile: true,
    hasTouch: true,
  });
  await touch.route('**/*', intercept);
  const redeemed=touch.waitForResponse(r=>r.url().endsWith('/deployment/customer-prefill'));
  await touch.goto('https://shop.test/client/#academic-customer='+menuTicket);
  await touch.locator('.launcher').waitFor();
  assert.equal(touch.url(),'https://shop.test/client/');
  assert.deepEqual(prefillRequests,['Bearer '+pageTicket,'Bearer '+menuTicket]);
  await touch.locator('#account').tap();
  const typed=touch.locator('#form [name=account]');
  await typed.fill('typed');
  await typed.fill('');
  releasePrefill();
  await (await redeemed).finished();
  await touch.evaluate(()=>new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(resolve))));
  assert.equal(await typed.inputValue(),'');
  assert.equal(await touch.locator('#form [name=password]').inputValue(),'');
  await touch.locator('#close').tap();
  await touch.locator('.launcher').tap();
  assert.equal(await typed.inputValue(),'customer');
  assert.equal(await touch.locator('#form [name=password]').inputValue(),samplePassword);
  await touch.locator('[data-auth=register]').tap();
  await touch.locator('[name=email]').fill('a@example.test');
  await touch.setViewportSize({ width: 844, height: 390 });
  assert.ok(await touch.locator('#language').isVisible());
  assert.equal(await touch.locator('[name=email]').inputValue(), 'a@example.test');
  assert.ok(await touch.locator('[data-code]').isEnabled());
  await touch.setViewportSize({ width: 390, height: 844 });
  assert.ok(await touch.locator('#language').isHidden());
  assert.equal(await touch.locator('.panel').count(), 0);
  await touch.close();
  assert.deepEqual(errors, []);
  console.log(
    'All passed',
    actions.map((a) => a.action),
  );
}
(async () => {
  const browser = await chromium.launch({
    headless: true,
    executablePath: process.env.BROWSER_EXECUTABLE || undefined,
  });
  try {
    await run(browser);
  } finally {
    await browser.close();
  }
})().catch((e) => {
  console.error(e.stack);
  process.exitCode = 1;
});
