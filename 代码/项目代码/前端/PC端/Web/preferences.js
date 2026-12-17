export const languages = {
  zh:'🇨🇳 简体中文', 'zh-Hant':'🇨🇳 繁體中文', bo:'🇨🇳 བོད་ཡིག', en:'🇺🇸 English', ja:'🇯🇵 日本語',
  fr:'🇫🇷 Français', es:'🇪🇸 Español', de:'🇩🇪 Deutsch', ru:'🇷🇺 Русский', ko:'🇰🇷 한국어',
};
export const themes = ['system','light','dark','glass'];

export function resolveLanguage(choice){
  if(choice!=='system')return Object.hasOwn(languages,choice)?choice:'zh';
  for(const locale of navigator.languages??[navigator.language]){
    const [base,...tags]=locale.toLowerCase().split('-');
    if(base==='zh'&&!tags.includes('hans')&&tags.some(tag=>['hant','tw','hk','mo'].includes(tag)))return 'zh-Hant';
    if(Object.hasOwn(languages,base))return base;
  }
  return 'zh';
}
