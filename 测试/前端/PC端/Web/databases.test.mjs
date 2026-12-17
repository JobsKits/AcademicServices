import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const read = path => readFile(new URL('../../../../代码/项目代码/' + path, import.meta.url), 'utf8');
const web = '前端/PC端/Web/';
const report = await read(web + 'databases.html');

test('商城静态页脚不含调试链接，调试报告在新标签页打开并可离线阅读', async () => {
  const shop = await read(web + 'index.html');
  assert.doesNotMatch(shop, /databases\.html/);
  assert.match(shop, /<footer>[\s\S]*?<span id="debug-report" hidden><\/span>/);
  const scriptSource = await read(web + 'shop.js');
  const link = scriptSource.match(/<a [^>]*href="\.\/databases\.html"[^>]*>/)?.[0];
  assert.ok(link?.includes('target="_blank"') && link.includes('rel="noopener"'));
  for (const platform of ['Web / H5', 'HarmonyOS', 'iOS', 'Android', 'Flutter Web', '微信小程序', 'MacOS', 'Windows', 'Python']) {
    assert.ok(report.includes(platform), platform);
  }
  for (const storage of ['localStorage', 'UserDefaults', 'SharedPreferences', 'wx.setStorageSync', 'preferences.json', 'settings.json']) {
    assert.ok(report.includes(storage), storage);
  }
  const script = await read(web + 'databases.js');
  assert.doesNotMatch(report + script, /\/api\/|postgres(?:ql)?:\/\/|DATABASE_URL|localStorage\.setItem/);
});

test('静态中文与商城文案一致，所有语言都有报告正文和锚点名称', async () => {
  const translations = JSON.parse(await read(web + 'Assets/shop_strings.json'));
  assert.equal(Object.keys(translations).length, 10);
  for (const [, key, fallback] of report.matchAll(/data-i="([^"]+)">([^<]+)/g)) {
    assert.equal(translations.zh[key], fallback, key);
  }
  for (const [, key] of report.matchAll(/data-(?:i|label)="([^"]+)"/g)) {
    for (const [language, copy] of Object.entries(translations)) {
      assert.ok(copy[key]?.trim(), language + ' / ' + key);
    }
  }
});

test('引擎要求、Go 驱动和 Flutter 插件版本与各自的代码依据一致', async () => {
  const backend = '后端/后端代码/';
  const check = await read(backend + 'internal/platform/deployment_postgres.go');
  const major = check.match(/version\s*\/\s*10000\s*!=\s*(\d+)/)?.[1];
  const driver = (await read(backend + 'go.mod')).match(/github\.com\/jackc\/(pgx\/v\d+)\s+v(\S+)/);
  assert.ok(major && driver);
  assert.ok(report.includes('PostgreSQL ' + major + '.x'));
  assert.ok(report.includes(driver[1] + ' ' + driver[2]));

  const rows = [...report.matchAll(/<tr>([\s\S]*?)<\/tr>/g)].map(match => match[1]);
  for (const [client, platforms] of [['移动端', ['iOS', 'Android']], ['后台管理端', ['Flutter Web']]]) {
    const lock = (await read('前端/' + client + '/Flutter/pubspec.lock')).replaceAll('\r\n', '\n');
    for (const platform of platforms) {
      const row = rows.find(text => text.includes(platform));
      const packages = ['shared_preferences'];
      if (platform === 'Flutter Web') packages.push('shared_preferences_web');
      for (const name of packages) {
        const entry = lock.split('\n  ' + name + ':\n')[1]?.split(/\n  \S/)[0];
        const version = entry?.match(/version: "([^"]+)"/)?.[1];
        assert.ok(version && row?.includes(name + ' ' + version), platform + ' / ' + name);
      }
    }
  }
});
