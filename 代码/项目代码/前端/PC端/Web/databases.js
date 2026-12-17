const root = document.documentElement;
const jumps = document.querySelector('.jumps');

function updateJumps() {
  jumps.hidden = root.scrollHeight <= root.clientHeight + 1;
}

async function applyShopPreferences() {
  const theme = localStorage.getItem('zhixu-native-theme');
  if (location.protocol === 'file:') return;
  const { themes, resolveLanguage } = await import('./preferences.js');
  if (themes.includes(theme)) root.dataset.theme = theme;
  const language = resolveLanguage(localStorage.getItem('zhixu-native-language'));
  if (language === 'zh') return;
  const response = await fetch('Assets/shop_strings.json');
  const strings = await response.json();
  if (!Object.hasOwn(strings, language)) return;
  const copy = strings[language];
  if (!copy.databases) return;
  root.lang = language;
  document.title = copy.databases + ' · 知序';
  for (const node of document.querySelectorAll('[data-i]')) {
    node.textContent = copy[node.dataset.i] || node.textContent;
  }
  for (const node of jumps.querySelectorAll('[data-label]')) {
    node.setAttribute('aria-label', copy[node.dataset.label]);
  }
}

window.addEventListener('resize', updateJumps);
if ('ResizeObserver' in window) new ResizeObserver(updateJumps).observe(document.body);
updateJumps();
// 本地文件、受限存储或翻译资源不可用时，保留内置中文报告。
applyShopPreferences().catch(() => {}).finally(updateJumps);
