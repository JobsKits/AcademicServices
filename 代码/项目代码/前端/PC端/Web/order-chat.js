let widgetScript;

function readImage(file) {
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = () => resolve(String(reader.result).split(',', 2)[1]);
    reader.onerror = () => reject(reader.error);
    reader.readAsDataURL(file);
  });
}

function loadWidget() {
  if (window.JobsIMDirectChat || window.JobsIMHostChat) {
    return Promise.resolve(window.JobsIMDirectChat || window.JobsIMHostChat);
  }
  if (!widgetScript) {
    widgetScript = new Promise((resolve, reject) => {
      const script = document.createElement('script');
      script.src = '/api/v1/jobsim/widget.js';
      script.onload = () => {
        if (window.JobsIMDirectChat || window.JobsIMHostChat) resolve(window.JobsIMDirectChat || window.JobsIMHostChat);
        else reject(new Error('JobsIM widget unavailable'));
      };
      script.onerror = () => {
        script.remove();
        reject(new Error('JobsIM widget unavailable'));
      };
      document.head.append(script);
    }).catch(error => {
      widgetScript = null;
      throw error;
    });
  }
  return widgetScript;
}

export function createOrderChat({root, state, request, escape, t, notify, orderAction, onLogin, openingMode}) {
  let widget;
  let panel;
  let page = '';
  let orderId = '';
  let revision = 0;
  let actionsView;
  let mountPending;
  let mountLanguage;
  const proofs = new Map();

  function order() {
    return state.orders.find(item => item.id === orderId);
  }

  function options() {
    return {
      label: t('contactCoordinator'),
      openingMode,
      resolveTarget,
      onNavigate() { location.hash = 'contact'; },
      onImageSent({conversationId, messageId}) {
        if (actionsView?.conversationId === conversationId && order()) {
          proofs.set(orderId, {conversation_id:conversationId, message_id:messageId});
          refreshActions();
        }
      },
      renderActions,
    };
  }

  async function resolveTarget({signal}) {
    if (!state.live) {
      onLogin();
      throw new Error(t('signInFirst'));
    }
    const activeOrder = orderId;
    const send = (action, data, options) => request('/jobsim/chat', {
      method:'POST', body:{action, ...(activeOrder?{order_id:activeOrder}:{}), ...data}, ...options,
    });
    const answer = await send('open', {}, {signal,timeoutMs:Math.max(state.timeout,15000)});
    const conversationId = answer.conversation_id;
    if (typeof conversationId !== 'string' || activeOrder !== orderId) throw new Error(t('reselect'));
    const chat = (action, data, options) => send(action, {conversation_id:conversationId, ...data}, options);
    return {
      kind: 'direct',
      conversationId,
      title: t('contactCoordinator'),
      async listMessages({signal}) {
        const result = await chat('messages', {}, {signal});
        return result.messages;
      },
      async sendText({text,clientId,signal}) {
        return chat('send_text', {text,client_id:clientId}, {signal});
      },
      async sendImage({file,clientId,signal}) {
        const data_base64 = await readImage(file);
        if (signal?.aborted) throw new DOMException('Image send cancelled', 'AbortError');
        return chat('send_image', {data_base64,content_type:file.type,filename:file.name,client_id:clientId}, {signal,timeoutMs:30000});
      },
      loadImage({messageId,signal}) {
        return chat('image', {message_id:messageId}, {blob:true,signal});
      },
    };
  }

  function paymentOpen(item) {
    return !item.course || ['trial_payment','course_payment'].includes(item.course.stage);
  }

  function refreshActions() {
    const view = actionsView;
    if (!view) return;
    const item = order();
    if (!item) {
      view.container.replaceChildren();
      return;
    }
    const proof = proofs.get(item.id);
    const payer = item.owner_id === state.user?.id;
    const coordinator = item.coordinator_id === state.user?.id;
    if (!payer && !coordinator) {
      view.container.replaceChildren();
      return;
    }
    const key = [state.lang,item.id,item.version,proof?.message_id].join(':');
    if (view.key === key) return;
    const draft = view.container.querySelector('textarea')?.value;
    const visibility = view.container.querySelector('[name=visible]')?.checked;
    const sameOrder = item.id === view.orderId;
    view.key = key;
    view.orderId = item.id;
    const role = payer?'payer':'coordinator';
    const ownRemark = item.remarks?.find(remark=>remark.author_role===role);
    const otherRemark = item.remarks?.find(remark=>remark.author_role!==role);
    const canMark = payer && paymentOpen(item) && item.payment_status==='pending_payment';
    const canReceive = coordinator && paymentOpen(item) && item.payment_status==='paid';
    const proofMatches = proof?.conversation_id === view.conversationId;
    const boundProof = item.payment_proof?.conversation_id === view.conversationId ? item.payment_proof.message_id : null;
    if (view.previewUrl) {
      URL.revokeObjectURL(view.previewUrl);
      view.previewUrl = null;
    }
    view.container.innerHTML = `<section class="chat-order-actions">
      <strong>${escape(item.product_snapshot.name)} · ${t(item.payment_status||item.status)}</strong>
      ${boundProof?`<div class="row"><button type="button" data-order-proof>${t('viewPaymentProof')}</button></div><img class="manual-qr" data-order-proof-image hidden alt="${escape(t('viewPaymentProof'))}">`:''}
      ${canMark?`<div class="row"><button type="button" data-payment-action="mark_paid" ${proofMatches?'':'disabled'}>${t('markPaid')}</button><span>${t(proofMatches?'proofReady':'sendProofFirst')}</span></div>`:''}
      ${canReceive?`<div class="row"><button type="button" data-payment-action="confirm_received">${t('confirmReceived')}</button><span>${t('verifyReceipt')}</span></div>`:''}
      ${otherRemark?`<p><strong>${t('otherOrderRemark')}</strong> ${escape(otherRemark.text)}</p>`:''}
      <form data-order-remark><label>${t('ownOrderRemark')}<textarea name="text" maxlength="500">${escape(sameOrder&&draft!==undefined?draft:ownRemark?.text)}</textarea></label>
      <label class="remark-visibility"><input type="checkbox" name="visible" ${(sameOrder&&visibility!==undefined?visibility:ownRemark?.visible??true)?'checked':''}> ${t('remarkVisible')}</label>
      <button type="submit">${t('save')}</button></form>
      <p class="chat-order-error" role="status"></p>
    </section>`;
    const write = async (button, action, data) => {
      button.disabled = true;
      const status = view.container.querySelector('.chat-order-error');
      status.textContent = '';
      try {
        await orderAction(item.id, action)(data);
        if (action==='mark_paid') proofs.delete(item.id);
        refreshActions();
      } catch (error) {
        if (status.isConnected) status.textContent = error.message;
      } finally {
        if (button.isConnected) button.disabled = false;
      }
    };
    const payment = view.container.querySelector('[data-payment-action]');
    if (payment) payment.onclick = () => {
      const action = payment.dataset.paymentAction;
      if (action==='confirm_received' && !window.confirm(t('verifyReceipt'))) return;
      write(payment, action, action==='mark_paid'?proof:{});
    };
    const preview = view.container.querySelector('[data-order-proof]');
    if (preview) preview.onclick = async () => {
      const image = view.container.querySelector('[data-order-proof-image]');
      if (view.previewUrl) {
        image.hidden = !image.hidden;
        return;
      }
      const status = view.container.querySelector('.chat-order-error');
      preview.disabled = true;
      try {
        const blob = await request('/jobsim/chat', {
          method:'POST', blob:true, signal:view.lifetime.signal,
          body:{action:'image', order_id:item.id, conversation_id:view.conversationId, message_id:boundProof},
        });
        if (actionsView!==view || !image.isConnected) return;
        view.previewUrl = URL.createObjectURL(blob);
        image.src = view.previewUrl;
        image.hidden = false;
        status.textContent = '';
      } catch (error) {
        if (status.isConnected) status.textContent = error.message;
      } finally {
        if (preview.isConnected) preview.disabled = false;
      }
    };
    const remark = view.container.querySelector('[data-order-remark]');
    remark.onsubmit = event => {
      event.preventDefault();
      const data = new FormData(remark);
      write(remark.querySelector('button'), 'save_remark', {text:data.get('text'), visible:data.has('visible')});
    };
  }

  function renderActions(container, {conversationId}) {
    const view = {container, conversationId, lifetime:new AbortController()};
    actionsView = view;
    refreshActions();
    return () => {
      view.lifetime.abort();
      if (view.previewUrl) URL.revokeObjectURL(view.previewUrl);
      if (actionsView === view) actionsView = null;
    };
  }

  function mount() {
    if (widget || !state.jobsimEnabled) return;
    if (mountPending) return mountPending;
    const previousRevision = revision;
    mountPending = loadWidget().then(library => {
      if (previousRevision !== revision) return;
      widget = library.mount(root, options());
      mountLanguage = state.lang;
    }).catch(() => {
      if (previousRevision === revision) notify(t('chatUnavailable'));
    }).finally(() => {
      if (previousRevision === revision) mountPending = null;
    });
    return mountPending;
  }

  async function open(id = '') {
    if (!state.jobsimEnabled) {
      notify(t('chatUnavailable'));
      return;
    }
    if (!state.live) {
      onLogin();
      return;
    }
    if (orderId !== id) {
      widget?.close();
      orderId = id;
    }
    root.hidden = false;
    await mount();
    widget?.open();
  }

  function update(nextPage) {
    if (page === 'contact' && nextPage !== page) {
      panel?.dispose();
      panel = null;
    }
    if (page !== nextPage && nextPage !== 'contact') {
      widget?.close();
      orderId = '';
    }
    page = nextPage;
    root.hidden = page !== 'home' && orderId === '';
    if (mountLanguage && mountLanguage !== state.lang) {
      widget?.dispose();
      widget = null;
    }
    if (page === 'home') mount();
    refreshActions();
  }

  async function openPage(container) {
    if (!state.jobsimEnabled) {
      container.textContent = t('chatUnavailable');
      return;
    }
    const previousRevision = revision;
    try {
      const library = await loadWidget();
      if (previousRevision === revision && container.isConnected) panel = library.mountPanel(container, options());
    } catch {
      if (container.isConnected) container.textContent = t('chatUnavailable');
    }
  }

  function reset() {
    revision++;
    widget?.dispose();
    panel?.dispose();
    widget = null;
    panel = null;
    mountPending = null;
    mountLanguage = null;
    actionsView = null;
    orderId = '';
    proofs.clear();
  }

  return {update, open, openPage, reset};
}
