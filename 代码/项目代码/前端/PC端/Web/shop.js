import { createOrderChat } from './order-chat.js';

const $ = s => document.querySelector(s);
const escape = v => String(v ?? '').replace(/[&<>"']/g, x => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[x]));
const languages = {'zh':'简体中文','zh-Hant':'繁體中文','bo':'བོད་ཡིག','en':'English','ja':'日本語','fr':'Français','es':'Español','de':'Deutsch','ru':'Русский','ko':'한국어'};
const storage = {get(k,d){try{return localStorage.getItem('zhixu-native-'+k)??d;}catch{return d;}},set(k,v){try{localStorage.setItem('zhixu-native-'+k,v);}catch{}}};
function apiAddress(value,migrateLoopback=false){
  try{
    if(typeof value!=='string'||/[?#]/.test(value))return '';
    const url=new URL(value);
    if(!url.hostname||url.username||url.password||url.search||url.hash)return '';
    if(migrateLoopback&&url.protocol==='http:'&&
      (['localhost','[::1]'].includes(url.hostname)||/^127(?:\.\d{1,3}){3}$/.test(url.hostname)))url.protocol='https:';
    return url.protocol==='https:'?url.href.replace(/\/+$/,''):'';
  }catch{return '';}
}
const defaultApi=location.protocol==='https:'?location.origin+'/api/v1':'https://127.0.0.1:8080/api/v1';
const savedApi=storage.get('api',defaultApi);
const api=apiAddress(savedApi,true)||defaultApi;
if(api!==savedApi)storage.set('api',api);
const state = {epoch:0,lang:storage.get('language','zh'),theme:storage.get('theme','system'),api,timeout:Number(storage.get('timeout','2500')),products:[],orders:[],demoOrders:[],user:null,token:'',live:false,source:'demo',category:'all',filter:'all',pending:null,banners:null};
const [strings, seed] = await Promise.all(['shop_strings.json','products.json'].map(x=>fetch('Assets/'+x).then(r=>r.json())));
state.products=structuredClone(seed);
const t = key => strings[state.lang]?.[key]??strings.zh[key]??key;
const money = n => '¥'+(Number(n)/100).toFixed(2);
function randomId(){
  if(typeof crypto.randomUUID==='function')return crypto.randomUUID();
  const bytes=crypto.getRandomValues(new Uint8Array(16));
  bytes[6]=(bytes[6]&15)|64;
  bytes[8]=(bytes[8]&63)|128;
  const hex=Array.from(bytes,value=>value.toString(16).padStart(2,'0')).join('');
  return [hex.slice(0,8),hex.slice(8,12),hex.slice(12,16),hex.slice(16,20),hex.slice(20)].join('-');
}
class ApiError extends Error {constructor(message,status=0){super(message);this.status=status;}}
async function request(path,{method='GET',body,key,signal,blob=false,timeoutMs=state.timeout}={}){
  const epoch=state.epoch;
  const api=apiAddress(state.api);
  if(!api)throw new ApiError(t('invalidLink'),422);
  const token=state.token;
  const controller=new AbortController();
  const cancel=()=>controller.abort();
  const timeout=setTimeout(cancel,timeoutMs);
  if(signal?.aborted)cancel();
  signal?.addEventListener('abort',cancel,{once:true});
  try{
    const response=await fetch(api.replace(/\/$/,'')+path,{method,signal:controller.signal,redirect:'error',headers:{'Content-Type':'application/json',...(token?{Authorization:'Bearer '+token}:{}),...(key?{'Idempotency-Key':key}:{})},body:body?JSON.stringify(body):undefined});
    if(epoch!==state.epoch)throw new ApiError(t('reselect'),499);
    if(response.status===401&&token){logout();throw new ApiError(t('signInFirst'),401);}
    if(blob&&response.ok){
      const contents=await response.blob();
      if(epoch!==state.epoch)throw new ApiError(t('reselect'),499);
      return contents;
    }
    let result;try{result=await response.json();}catch{throw new ApiError(t('unexpected_response'),response.ok?0:response.status);}
    if(epoch!==state.epoch)throw new ApiError(t('reselect'),499);
    if(!response.ok)throw new ApiError(result?.error?.message??result?.message??String(result?.error??response.status),response.status);
    return result;
  }catch(error){if(epoch!==state.epoch)throw new ApiError(t('reselect'),499);throw error;}finally{clearTimeout(timeout);signal?.removeEventListener('abort',cancel);}
}
const recoverable = e => !e.status || e.status>=500;
let refreshRevision = 0;
let activeWrite = null;
let formRevision = 0;
let bannerIndex = 0;
let carouselTimer;
let chatAfterLogin = false;
let pageAfterLogin = '';
let activeQR = '';
const motionPreference=matchMedia('(prefers-reduced-motion: reduce)');
const hoverPreference=matchMedia('(hover: hover)');
const privatePage = page => page === 'orders' || page === 'mine';
state.registrationEmailVerificationRequired = true;
const orderChat=createOrderChat({
  root:$('#jobsim-host'), state, request, escape, t, notify, orderAction,
  openingMode:document.documentElement.dataset.jobsimOpeningMode,
  onLogin(){auth('login',true);},
});
const validProduct = p => p && typeof p.id === 'string' && typeof p.name === 'string'
  && Number.isSafeInteger(p.version) && p.version > 0 && Number.isSafeInteger(p.price_minor) && p.price_minor >= 0
  && typeof p.active === 'boolean' && typeof p.in_stock === 'boolean'
  && (!p.sections || (Array.isArray(p.sections) && p.sections.every(s => typeof s.title === 'string' && typeof s.body === 'string')));
const validOrder = o => o && typeof o.id === 'string' && Number.isSafeInteger(o.version) && o.version > 0
  && Number.isSafeInteger(o.amount_minor) && o.amount_minor >= 0 && typeof o.status === 'string'
  && o.product_snapshot && typeof o.product_snapshot.name === 'string';
function notify(message){$('#notice').textContent=message;$('#notice').hidden=false;clearTimeout(notify.timer);notify.timer=setTimeout(()=>$('#notice').hidden=true,6000);}
function applyPreferences(){document.documentElement.lang=state.lang;document.documentElement.dataset.theme=state.theme;document.querySelectorAll('[data-i]').forEach(e=>e.textContent=t(e.dataset.i));}
function image(product){return product.image||'Assets/'+(product.category_id??'graduation')+'.png';}
function picture(src,cls=''){return `<img class="${cls}" src="${escape(src.startsWith('Assets/')?src:'Assets/brand.svg')}" ${src.startsWith('Assets/')?'':`data-remote="${escape(src)}"`} alt="" loading="lazy" onerror="this.onerror=null;this.src='Assets/brand.svg'">`;}
function hydratePictures(){
  for(const image of document.querySelectorAll('img[data-remote]')){
    const source=image.dataset.remote;
    delete image.dataset.remote;
    let url;
    try{url=new URL(source,state.api);}catch{continue;}
    if(url.protocol!=='https:'&&!/^data:image\/(png|jpe?g|webp|gif);base64,/i.test(source))continue;
    if(url.username||url.password)continue;
    const loader=new Image();
    loader.onload=()=>{if(image.isConnected)image.src=url.href;};
    loader.src=url.href;
  }
}
function bannerItems(){return state.banners??['graduation','journal','editing'].map(category=>({id:category,image:'Assets/'+category+'.png',title:t(category)}));}
function bannerVisual(banner){
  let target;
  try{const u=new URL(banner.target_url);if(u.protocol==='https:'&&!u.username&&!u.password)target=u.href;}catch{}
  const visual=picture(banner.image||'Assets/brand.svg');
  return target?`<a href="${escape(target)}" target="_blank" rel="noopener noreferrer" aria-label="${escape(banner.title||t('details'))}">${visual}</a>`:visual;
}
function carousel(){
  const items=bannerItems();
  if(!items.length)return '';
  bannerIndex%=items.length;
  return `<div class="banner-visual">${bannerVisual(items[bannerIndex])}</div>`
    + (items.length>1?`<div class="banner-dots">${items.map((b,i)=>`<button type="button" data-banner="${i}" aria-label="${escape(b.title||t('banners'))}" aria-pressed="${i===bannerIndex}"><span></span></button>`).join('')}</div>`:'');
}
function selectBanner(index){
  const container=$('#carousel');
  const items=bannerItems();
  if(!container||items.length<2)return;
  bannerIndex=index%items.length;
  container.querySelector('.banner-visual').innerHTML=bannerVisual(items[bannerIndex]);
  container.querySelectorAll('[data-banner]').forEach((dot,i)=>dot.setAttribute('aria-pressed',String(i===bannerIndex)));
  hydratePictures();
  scheduleCarousel();
}
function scheduleCarousel(){
  clearTimeout(carouselTimer);
  const container=$('#carousel');
  const focus=document.activeElement;
  if(!container||document.hidden||motionPreference.matches||$('#modal').open||bannerItems().length<2)return;
  if(hoverPreference.matches&&container.matches(':hover'))return;
  if(container.contains(focus)&&focus?.matches(':focus-visible'))return;
  carouselTimer=setTimeout(()=>selectBanner(bannerIndex+1),5000);
}
function empty(key){return `<section class="empty">${picture('Assets/brand.svg')}<h2>${t(key)}</h2><p>${t('emptyHint')}</p><button data-action="reload">${t('reload')}</button></section>`;}
function render(){
  applyPreferences();
  const requestedPage=location.hash.slice(1)||'home';
  const requiresLogin=!state.user&&privatePage(requestedPage);
  if(requiresLogin)history.replaceState(history.state,'','#home');
  const page=requiresLogin?'home':requestedPage;
  orderChat.update(page);
  $('nav').querySelectorAll('a').forEach(a=>a.setAttribute('aria-current',a.hash==='#'+page?'page':'false'));
  $('#account').textContent=state.user?.name??t('login');$('#source').textContent=t(state.source==='live'?'online':'offline');
  const main=$('#main');
  if(page==='orders'){
    main.innerHTML=`<h1>${t('myOrders')}</h1><div class="filters">${['all','pending_payment','pending_completion','pending_review','completed','cancelled'].map(s=>`<button data-filter="${s}" class="${state.filter===s?'selected':''}">${t(s)}</button>`).join('')}</div>`+orderList();
  }else if(page==='mine'){
    main.innerHTML=`<h1>${t('mine')}</h1>${picture(state.user.avatar_url||'Assets/brand.svg','account-avatar')}<h2>${escape(state.user.name)}</h2><p>${escape(state.user.email??state.user.username??'')}</p><div class="row"><button data-action="profile">${t('saveProfile')}</button><button data-action="settings">${t('settings')}</button><button data-action="logout">${t('logout')}</button></div>`;
  }else if(page==='contact'){
    const key=state.epoch+':'+state.jobsimEnabled;
    if(main.dataset.chatPageKey!==key||!main.querySelector('#jobsim-page')){
      main.innerHTML=`<a href="#home">${t('back')}</a><h1>${t('contactCoordinator')}</h1><div id="jobsim-page"></div>`;
      main.dataset.chatPageKey=key;
      orderChat.openPage(main.querySelector('#jobsim-page'));
    }
  }else if(page.startsWith('product/')){
    let id;try{id=decodeURIComponent(page.slice(8));}catch{}
    const p=state.products.find(x=>x.id===id);
    main.innerHTML=!p?empty('emptyProducts'):`<article class="detail"><a href="#home">${t('back')}</a><h1>${escape(p.name)}</h1>${picture(image(p))}<p class="price">${money(p.price_minor)}</p><p class="prose">${escape(p.description)}</p>${(p.sections??[]).map(s=>`<h2>${escape(s.title)}</h2><p class="prose">${escape(s.body)}</p>`).join('')}${!state.user||state.user.role==='customer'?`<button class="primary" data-buy="${escape(p.id)}" ${!p.in_stock?'disabled':''}>${t(p.in_stock?(state.paymentMode==='manual'&&p.kind==='course'?'requestCourse':'buy'):'outOfStock')}</button>`:''}</article>`;
  }else{
    const products=state.products.filter(p=>p.active&&(state.category==='all'||p.category_id===state.category));
    const slides=carousel();
    main.innerHTML=`<section class="hero${slides?'':' hero-without-carousel'}"><div><h1>${t('hero')}</h1><p>${t('intro')}</p></div>${slides?`<div id="carousel" aria-label="${escape(t('banners'))}">${slides}</div>`:''}</section><div class="filters">${['all','graduation','journal','editing'].map(c=>`<button data-category="${c}" class="${state.category===c?'selected':''}">${t(c)}</button>`).join('')}</div>`+(products.length?`<div class="grid">${products.map(p=>`<article class="card">${picture(image(p))}<div class="card-body"><span class="tag">${t(p.category_id)} / ${t(p.kind)}</span><h2>${escape(p.name)}</h2><p>${escape(p.summary)}</p><div class="card-bottom"><span class="price">${money(p.price_minor)}</span><a class="primary details-link" href="#product/${encodeURIComponent(p.id)}">${t('details')}</a></div></div></article>`).join('')}</div>`:empty('emptyProducts'));
  }
  const container=$('#carousel');
  if(container){
    container.onmouseenter=scheduleCarousel;
    container.onmouseleave=scheduleCarousel;
    container.onfocusin=scheduleCarousel;
    container.onfocusout=()=>queueMicrotask(scheduleCarousel);
  }
  hydratePictures();
  scheduleCarousel();
  if(requiresLogin)auth('login',false,requestedPage);
}
function orderList(){
  const list=state.orders.filter(o=>state.filter==='all'||state.filter===o.status);
  if(!list.length)return empty('emptyOrders');
  return list.map(orderCard).join('');
}
function actionButton(order, action){
  return `<button data-order="${escape(order.id)}" data-command="${action}">${t(action)}</button>`;
}
function orderCard(o){
  const manual=Boolean(o.payment_status);
  const payer=o.owner_id===state.user?.id||(!state.live&&state.user?.id==='demo-customer');
  const coordinator=o.coordinator_id===state.user?.id;
  const c=o.course;
  const stage=c?.stage;
  const ended=['cancelled','completed'].includes(o.status);
  const pending=o.status==='pending_payment';
  const awaitingPayment=manual
    ? o.payment_status==='pending_payment'&&(!stage||['trial_payment','course_payment'].includes(stage))
    : !state.live||state.paymentMode==='mock'||(!state.paymentMode&&state.demoMode);
  const mayCancel=pending&&(!manual||o.payment_status==='pending_payment'&&(!stage||['awaiting_assignment','trial_payment'].includes(stage)));
  const actions=[];
  if(payer&&o.editable)actions.push(`<button data-edit="${escape(o.id)}">${t('editRequirements')}</button>`);
  if(payer&&pending&&awaitingPayment)actions.push(`<button data-pay="${escape(o.id)}" class="primary">${t('checkout')}</button>`);
  if(payer&&mayCancel)actions.push(actionButton(o,'cancel'));
  if(manual&&(payer||coordinator))actions.push(`<button data-chat="${escape(o.id)}">${t('orderChat')}</button>`);
  if(coordinator&&stage==='awaiting_assignment'&&!ended)actions.push(actionButton(o,'assign_teacher'));
  if(coordinator&&stage==='trial'&&!ended)actions.push(actionButton(o,'complete_trial'));
  if(payer&&stage==='trial_decision'&&!ended)actions.push(actionButton(o,'accept_trial'),actionButton(o,'decline_trial'));
  if(coordinator&&['course_payment','course_confirmed'].includes(stage)&&o.fulfillment_status==='pending'&&!ended)actions.push(actionButton(o,'schedule_course'));
  if(coordinator&&stage==='course_confirmed'&&o.status!=='cancelled'){
    if(!c.followed_up_at)actions.push(actionButton(o,'record_follow_up'));
    if(!c.teacher_settled_at)actions.push(actionButton(o,'record_teacher_settlement'));
  }
  if(coordinator&&o.status==='pending_completion'&&(!c||c.schedule)){
    if(o.fulfillment_status==='pending')actions.push(actionButton(o,'start'));
    if(o.fulfillment_status==='in_progress')actions.push(actionButton(o,'deliver'));
  }
  if(payer&&o.status==='pending_completion'&&o.fulfillment_status==='delivered')actions.push(actionButton(o,'accept'));
  if(payer&&o.status==='pending_review')actions.push(`<button data-review="${escape(o.id)}">${t('review')}</button>`);
  const distinctPayment=o.payment_status&&o.payment_status!==o.status
    &&(o.status!=='cancelled'||o.payment_status!=='pending_payment');
  const showOrderStatus=!(o.status==='pending_payment'&&distinctPayment);
  return `<article class="order"><small>${escape(o.id)}</small><h2>${escape(o.product_snapshot?.name)}</h2>
    <div class="row"><strong class="price">${money(stage==='trial_payment'?c.trial_amount_minor:o.amount_minor)}</strong>
    ${showOrderStatus?`<span>${t(o.status)}</span>`:''}${distinctPayment?`<span>${t(o.payment_status)}</span>`:''}<span>${t(o.fulfillment_status)}</span></div>
    ${c?`<dl class="course-facts"><dt>${t('course')}</dt><dd>${t(stage)}</dd>
      <dt>${t('trialDetails')}</dt><dd>${money(c.trial_amount_minor)} · ${escape(c.trial_minutes)} ${t('durationMinutes')}</dd>
      ${c.teacher?`<dt>${t('teacher')}</dt><dd>${escape(c.teacher)}</dd>`:''}
      ${c.schedule?`<dt>${t('schedule')}</dt><dd>${escape(c.schedule)}</dd>`:''}
      ${c.followed_up_at?`<dt>${t('record_follow_up')}</dt><dd>${t('recorded')}</dd>`:''}
      ${c.teacher_settled_at?`<dt>${t('record_teacher_settlement')}</dt><dd>${t('recorded')}</dd>`:''}</dl>`:''}
    <p class="prose">${escape(o.requirements)}</p>
    ${o.delivery_text?`<h3>${t('delivered')}</h3><p class="prose">${escape(o.delivery_text)}</p>`:''}
    <div class="row">${actions.join('')}</div></article>`;
}
async function refresh(){
  const epoch=state.epoch;
  const revision=++refreshRevision;
  const current=()=>epoch===state.epoch && revision===refreshRevision;
  let config, banners, products, orders;
  try{config=await request('/shop-config');}catch{}
  if(!current())return;
  state.registrationEmailVerificationRequired=config?.registration_email_verification_required!==false;
  state.debugMode=config?.debug_mode===true;
  updateRegistrationCodeFields();
  updatePasswordRequirements();
  try{
    const r=await request('/banners');
    if(Array.isArray(r.banners)){
      const items=r.banners.filter(banner=>typeof banner?.image==='string'&&banner.image.trim());
      if(items.length||!r.banners.length)banners=items;
    }
  }catch{}
  if(!current())return;
  try{
    const p=await request('/products');
    if(!Array.isArray(p.products)||!p.products.every(validProduct))throw new ApiError(t('unexpected_response'));
    products=p.products;
    if(state.live){
      const o=await request('/shop-orders');
      if(!Array.isArray(o.orders)||!o.orders.every(validOrder))throw new ApiError(t('unexpected_response'));
      orders=o.orders;
    }
  }catch(e){if(!current())return;if(state.source==='live')notify(t('updateFailed'));}
  if(!current())return;
  if(config){
    state.demoMode=config.demo_mode===true;
    state.paymentMode=config.payment_mode;
    state.jobsimEnabled=config.jobsim_enabled===true;
  }
  if(banners)state.banners=banners;
  if(products){state.products=products;if(!state.user||state.live)state.source='live';}
  if(orders&&!activeWrite)state.orders=orders;
  if(!state.live)state.orders=state.demoOrders;
  render();
}
function field(key,value='',type='text',optionalLabel=''){return `<label>${t(optionalLabel||key)}<input name="${key}" type="${type}" value="${escape(value)}" ${optionalLabel||['api','timeout'].includes(key)?'':'required'}></label>`;}
function area(key,value=''){return `<label>${t(key)}<textarea name="${key}">${escape(value)}</textarea></label>`;}
let submit;
function releaseQR(){if(activeQR){URL.revokeObjectURL(activeQR);activeQR='';}}
function clearLoginDestination(){chatAfterLogin=false;pageAfterLogin='';}
function closeDialog(){formRevision++;clearLoginDestination();releaseQR();$('#modal').close();}
function modal(title,html,handler,button='save'){releaseQR();formRevision++;$('#submit').disabled=false;$('#dialog-content').innerHTML=`<h2>${t(title)}</h2>${html}`;$('#form-error').textContent='';$('#submit').textContent=t(button);submit=handler;if(!$('#modal').open)$('#modal').showModal();scheduleCarousel();}
function codeFields(purpose){
  return `<button type="button" data-code="${purpose}">${t('sendCode')}</button>${field('code')}`;
}
function updateRegistrationCodeFields(){
  const fields=$('#registration-code');
  if(!fields)return;
  fields.hidden=fields.disabled=!(state.registrationEmailVerificationRequired&&$('#form [name=email]').value.trim());
}
const passwordMinimum=()=>state.debugMode===true?4:8;
const passwordRequirements=()=>t('passwordRequirements').replace('{min}',passwordMinimum());
function updatePasswordRequirements(){
  const hint=$('#password-requirements');
  if(hint)hint.textContent=passwordRequirements();
}
function auth(mode='login',resumeChat=chatAfterLogin,resumePage=pageAfterLogin){
  if(state.user)logout(false);
  chatAfterLogin=resumeChat;
  pageAfterLogin=resumePage;
  const tabs=`<div class="auth-tabs">${['login','register','forgotPassword'].map(x=>`<button type="button" data-auth="${x}">${t(x)}</button>`).join('')}</div>`;
  const password=field('password','','password');
  const inputs=mode==='login'
    ? field('account')+password
    : (mode==='register'
      ? field('username')+field('email','','email','optionalEmail')+`<fieldset id="registration-code" hidden disabled>${codeFields('register')}</fieldset>`
      : field('email','','email')+codeFields('reset_password'))+password+field('confirmPassword','','password');
  const hint=mode==='login'?t('loginHint'):passwordRequirements();
  modal(mode,tabs+inputs+`<p${mode==='login'?'':' id="password-requirements"'}>${hint}</p>`,async data=>{
    const revision=formRevision;
    if(mode==='login'){
      try{
        const r=await request('/auth/login',{method:'POST',body:data});
        if(revision!==formRevision)return false;
        if(!['customer','admin','coordinator'].includes(r.user?.role)||!r.token)throw new ApiError(t('customer'),403);
        state.token=r.token;state.user=r.user;state.live=true;state.orders=[];
      }catch(e){
        if(revision!==formRevision)return false;
        if(!recoverable(e)||data.account!=='customer'||data.password!=='demo-customer')throw e;
        state.user={id:'demo-customer',name:'customer',username:'customer',role:'customer'};state.live=false;state.source='demo';state.products=structuredClone(seed);state.orders=state.demoOrders;
      }
    }else{
      if(data.password!==data.confirmPassword)throw new ApiError(t('required'));
      if(Array.from(data.password).length<passwordMinimum()||new TextEncoder().encode(data.password).length>512){
        throw new ApiError(passwordRequirements(),422);
      }
      const email=(data.email??'').trim();
      const body={password:data.password,confirm_password:data.confirmPassword};
      if(mode==='register')body.username=data.username;
      if(email)body.email=email;
      if(mode!=='register'||(email&&state.registrationEmailVerificationRequired))body.code=data.code;
      await request('/auth/'+(mode==='register'?'register':'reset-password'),{method:'POST',body});
      if(revision!==formRevision)return false;
      if(mode==='register'){
        auth('login',chatAfterLogin,pageAfterLogin);
        $('#form [name=account]').value=data.username;
      }else auth();
      return false;
    }
    if(pageAfterLogin){
      const destination=pageAfterLogin;
      clearLoginDestination();
      location.hash=destination;
      return true;
    }
    await refresh();
    if(revision===formRevision&&chatAfterLogin&&state.live){
      closeDialog();
      orderChat.open();
    }
    return true;
  },'continueAuth');
  if(mode==='register')$('#form [name=email]').oninput=()=>{
    $('#registration-code [name=code]').value='';
    $('#form-error').textContent='';
    updateRegistrationCodeFields();
  };
}
function settings(){
  const select=(key,options)=>`<label>${t(key)}<select name="${key}">${Object.entries(options).map(([v,s])=>`<option value="${v}" ${state[key=== 'language'?'lang':key]===v?'selected':''}>${escape(s)}</option>`).join('')}</select></label>`;
  modal('settings',select('language',languages)+select('theme',Object.fromEntries(['system','light','dark'].map(k=>[k,t(k)])))+field('api',state.api,'url')+field('timeout',state.timeout,'number'),async d=>{
    const address=apiAddress(d.api);if(!address)throw new ApiError(t('invalidLink'));
    if(!Number.isFinite(+d.timeout)||+d.timeout<500||+d.timeout>10000)throw new ApiError(t('timeout'));
    if(address!==state.api){state.api=address;state.registrationEmailVerificationRequired=true;state.debugMode=false;logout();}
    state.lang=d.language;state.theme=d.theme;state.timeout=+d.timeout;for(const k of ['language','theme','timeout'])storage.set(k,d[k]);storage.set('api',address);render();await refresh();
  });
}
function logout(closeForm=true){state.epoch++;refreshRevision++;activeWrite=null;clearLoginDestination();orderChat.reset();state.source='demo';state.products=structuredClone(seed);state.banners=null;state.user=null;state.token='';state.live=false;state.orders=[];state.demoOrders=[];state.pending=null;if(privatePage(location.hash.slice(1)))history.replaceState(history.state,'','#home');if(closeForm)closeDialog();render();}
async function mutate(path,body){
  if(!state.user)throw new ApiError(t('signInFirst'),401);
  if(activeWrite)throw new ApiError(t('pendingWrite'),409);
  const existing=state.pending;
  if(existing&&(existing.path!==path||JSON.stringify(existing.body)!==JSON.stringify(body)))throw new ApiError(t('pendingWrite'));
  const key=existing?.key??'web-shop-'+randomId();
  const epoch=state.epoch, live=state.live, ticket={};
  state.pending={path,body:structuredClone(body),key};
  activeWrite=ticket;
  refreshRevision++;
  try{
    const r=await request(path,{method:'POST',body,key});
    if(epoch!==state.epoch)return;
    if(!validOrder(r.order))throw new ApiError(t('unexpected_response'));
    if(path==='/shop-orders'){
      if(r.order.product_snapshot.id!==body.product_id)throw new ApiError(t('unexpected_response'));
    }else if(path!=='/shop-orders/'+encodeURIComponent(r.order.id)+'/actions'||r.order.version<=body.expected_version)throw new ApiError(t('unexpected_response'));
    state.pending=null;state.source='live';state.orders=[r.order,...state.orders.filter(o=>o.id!==r.order.id)];
  }catch(e){
    if(epoch!==state.epoch)throw e;
    if(!recoverable(e)){state.pending=null;throw e;}
    if(live)throw new ApiError(t('pendingWrite'));
    demoMutation(path,body);state.pending=null;
  }finally{
    if(activeWrite===ticket){activeWrite=null;refreshRevision++;}
  }
  render();
}
function demoMutation(path,body){
  let order;
  if(path==='/shop-orders'){
    const p=state.products.find(p=>p.id===body.product_id);if(!p?.in_stock||p.version!==body.product_version)throw new ApiError(t('version'));
    order={id:'demo-'+randomId(),owner_id:state.user.id,product_snapshot:structuredClone(p),amount_minor:p.price_minor,status:'pending_payment',fulfillment_status:'pending',version:1,editable:true,...body};state.demoOrders.unshift(order);
  }else{
    order=state.demoOrders.find(o=>path.includes(o.id));if(!order||order.version!==body.expected_version)throw new ApiError(t('version'));
    if(body.action==='pay'&&order.status==='pending_payment'){order.status='pending_completion';order.payment={mode:'mock',channel:body.channel};}
    else if(body.action==='cancel'&&order.status==='pending_payment')order.status='cancelled';
    else if(body.action==='edit'&&order.editable)Object.assign(order,{requirements:body.requirements,contact:body.contact,delivery_requirements:body.delivery_requirements});
    else if(body.action==='accept'&&order.fulfillment_status==='delivered')order.status='pending_review';
    else if(body.action==='review'&&order.status==='pending_review'){order.status='completed';order.review={rating:+body.rating,text:body.text};}
    else throw new ApiError(t('state'));order.version++;
  }
  state.orders=state.demoOrders;state.source='demo';
}
function buy(id){if(!state.user){auth();return;}const p=state.products.find(p=>p.id===id);modal('buy',`<h3>${escape(p.name)} · ${money(p.price_minor)}</h3>${area('requirements')}${field('contact')}${area('deliveryRequirements')}`,d=>mutate('/shop-orders',{product_id:p.id,product_version:p.version,requirements:d.requirements,contact:d.contact,delivery_requirements:d.deliveryRequirements}),'buy');}
function orderAction(id,action){const o=state.orders.find(o=>o.id===id);return extra=>mutate('/shop-orders/'+encodeURIComponent(id)+'/actions',{action,expected_version:o.version,...extra});}
async function checkout(id){
  const order=state.orders.find(o=>o.id===id);
  if(!order)return;
  if(!order.payment_status){
    if(state.live&&state.paymentMode!=='mock'&&!state.demoMode){notify(t('paymentUnavailable'));return;}
    modal('checkout',`<p>${t('mockHint')}</p><label>${t('checkout')}<select name="channel"><option value="alipay">${t('alipay')}</option><option value="wechat">${t('wechat')}</option></select></label>`,orderAction(id,'pay'),'confirmPay');
    return;
  }
  if(!state.jobsimEnabled){notify(t('chatUnavailable'));return;}
  const amount=order.course?.stage==='trial_payment'?order.course.trial_amount_minor:order.amount_minor;
  const debug=state.debugMode===true;
  modal(debug?'debugPayment':'wechat',`<p class="price">${money(amount)}</p><img id="manual-qr" class="manual-qr" alt="${escape(t(debug?'debugPayment':'paymentQR'))}" hidden><p>${t(debug?'sendDebugProof':'scanAndSendProof')}</p>`,()=>{
    closeDialog();
    orderChat.open(id);
    return false;
  },'sendPaymentProof');
  const revision=formRevision;
  try{
    const image=await request('/shop-payment-qr',{blob:true});
    if(revision!==formRevision||!$('#modal').open)return;
    const qr=$('#manual-qr');
    activeQR=URL.createObjectURL(image);
    qr.src=activeQR;
    qr.hidden=false;
  }catch(error){
    if(revision===formRevision)$('#form-error').textContent=error.message||t('paymentUnavailable');
  }
}
function showOrderAction(id,action){
  const order=state.orders.find(o=>o.id===id);
  if(!order)return;
  const fieldName={assign_teacher:'teacher',schedule_course:'schedule',deliver:'text'}[action];
  const content=fieldName?area(fieldName,order.course?.[fieldName]??''):`<p>${t(action)}</p>`;
  const perform=orderAction(id,action);
  modal(action,content,d=>perform(fieldName?{[fieldName]:d[fieldName]}:{}),fieldName?'save':action);
}
document.addEventListener('click',async event=>{
  const accountLink=event.target.closest('nav a[href="#orders"], nav a[href="#mine"]');
  if(accountLink&&!state.user&&event.button===0&&!event.metaKey&&!event.ctrlKey&&!event.shiftKey&&!event.altKey){
    event.preventDefault();
    auth('login',false,accountLink.hash.slice(1));
    return;
  }
  const e=event.target.closest('button');if(!e)return;
  if(e.dataset.banner!==undefined)selectBanner(Number(e.dataset.banner));
  if(e.dataset.category){state.category=e.dataset.category;render();}
  if(e.dataset.filter){state.filter=e.dataset.filter;render();}
  if(e.dataset.auth)auth(e.dataset.auth);
  if(e.dataset.action==='reload')await refresh();
  if(e.dataset.action==='logout')logout();
  if(e.dataset.action==='settings')settings();
  if(e.dataset.buy)buy(e.dataset.buy);
  if(e.dataset.pay)await checkout(e.dataset.pay);
  if(e.dataset.chat)orderChat.open(e.dataset.chat);
  if(e.dataset.order)showOrderAction(e.dataset.order,e.dataset.command);
  if(e.dataset.edit){const o=state.orders.find(o=>o.id===e.dataset.edit);modal('editRequirements',area('requirements',o.requirements)+field('contact',o.contact)+area('deliveryRequirements',o.delivery_requirements),d=>orderAction(o.id,'edit')({requirements:d.requirements,contact:d.contact,delivery_requirements:d.deliveryRequirements}));}
  if(e.dataset.review)modal('review',`<label>${t('rating')}<select name="rating">${[5,4,3,2,1].map(v=>`<option>${v}</option>`).join('')}</select></label>${area('text')}`,d=>{if(!d.text.trim())throw new ApiError(t('requiredReview'));return orderAction(e.dataset.review,'review')({rating:+d.rating,text:d.text});},'review');
  if(e.dataset.code){
    const input=$('#form [name=email]');
    const email=input.value.trim(),revision=formRevision;
    if(!input.reportValidity()||!email)return;
    const current=()=>revision===formRevision&&input.value.trim()===email&&(e.dataset.code!=='register'||state.registrationEmailVerificationRequired);
    e.disabled=true;
    try{
      const result=await request('/auth/email-code',{method:'POST',body:{email,purpose:e.dataset.code},timeoutMs:Math.max(state.timeout,15000)});
      if(current())$('#form-error').textContent=result.demo_code?t('demoCode')+': '+result.demo_code:t('codeSent');
    }catch(error){if(current())$('#form-error').textContent=error.message;}
    finally{e.disabled=false;}
  }
  if(e.dataset.action==='profile')modal('saveProfile',field('username',state.user.username||state.user.name)+`<label>${t('uploadAvatar')}<input name="avatar" type="file" accept="image/png,image/jpeg,image/webp"></label>`,async d=>{
    const epoch=state.epoch;const file=$('#form [name=avatar]').files[0];let avatar;
    if(file){if(file.size>2*1024*1024)throw new ApiError(t('invalidAvatar'));avatar=await new Promise((ok,no)=>{const r=new FileReader();r.onload=()=>ok(r.result);r.onerror=no;r.readAsDataURL(file);});}
    if(epoch!==state.epoch)throw new ApiError(t('reselect'),499);
    try{const r=await request('/auth/profile',{method:'PUT',body:{username:d.username,...(avatar?{avatar:avatar}:{})}});if(!r.user||r.user.id!==state.user?.id)throw new ApiError(t('unexpected_response'));state.user=r.user;}
    catch(error){if(state.live||!recoverable(error))throw error;Object.assign(state.user,{name:d.username,username:d.username,...(avatar?{avatar_url:avatar}:{})});}render();
  });
});
$('#form').onsubmit=async e=>{e.preventDefault();const revision=formRevision;const handler=submit;$('#submit').disabled=true;$('#form-error').textContent='';try{const done=await handler(Object.fromEntries(new FormData(e.target)));if(done!==false&&revision===formRevision)$('#modal').close();}catch(error){if(revision===formRevision)$('#form-error').textContent=error.message;}finally{if(revision===formRevision)$('#submit').disabled=false;}};
$('#close').onclick=closeDialog;$('#modal').addEventListener('cancel',()=>{formRevision++;clearLoginDestination();});$('#account').onclick=()=>state.user?location.hash='mine':auth();$('#settings').onclick=settings;$('#reload').onclick=()=>refresh();
window.addEventListener('hashchange',()=>{render();window.scrollTo(0,0);refresh();});window.addEventListener('focus',()=>refresh());
document.addEventListener('visibilitychange',scheduleCarousel);motionPreference.addEventListener('change',scheduleCarousel);$('#modal').addEventListener('close',()=>{releaseQR();scheduleCarousel();});
render();refresh();
