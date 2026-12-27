(function () {
  'use strict';
  if (window.__telegramCloneInstalled) return;
  window.__telegramCloneInstalled = true;
  var isTelegram = function () {
    return location.protocol === 'https:' &&
      location.hostname === 'web.telegram.org';
  };
  var normalize = function (s) {
    return (s || '').replace(/\r\n?/g, '\n').replace(/[ \t]+/g, ' ')
      .replace(/\n{3,}/g, '\n\n').trim();
  };
  var hashText = function (s) {
    var h = 0;
    for (var i = 0; i < s.length; i++) {
      h = ((h << 5) - h + s.charCodeAt(i)) | 0;
    }
    return String(h);
  };
  var visible = function (el) {
    return !!el && el.getClientRects().length > 0 &&
      !el.disabled && el.getAttribute('aria-disabled') !== 'true';
  };
  var post = function (kind, text) {
    if (window.ipc) window.ipc.postMessage(kind + '\n' + text);
  };
  var COMPOSER_SELECTORS = [
    '.input-message-container .input-message-input[contenteditable="true"]',
    '.input-message-input[contenteditable="true"]',
    '#editable-message-text[contenteditable="true"]',
    '#editable-message-text',
    '.message-input-wrapper [contenteditable="true"]',
    '#message-input-text'
  ];
  var findComposer = function () {
    for (var i = 0; i < COMPOSER_SELECTORS.length; i++) {
      var el = document.querySelector(COMPOSER_SELECTORS[i]);
      if (visible(el)) return el;
    }
    var candidates = Array.prototype.slice.call(
      document.querySelectorAll('[contenteditable="true"], textarea')
    ).filter(visible);
    if (!candidates.length) return null;
    candidates.sort(function (a, b) {
      return b.getBoundingClientRect().top - a.getBoundingClientRect().top;
    });
    return candidates[0];
  };
  var composerText = function (composer) {
    if (!composer) return '';
    var text = composer.value !== undefined
      ? composer.value
      : (composer.innerText || composer.textContent || '');
    return normalize(text);
  };
  var applying = false;
  var sendToken = 0;
  var setComposerText = function (composer, text) {
    applying = true;
    try {
      composer.focus();
      if (composer.tagName === 'TEXTAREA' || composer.value !== undefined) {
        var setter = Object.getOwnPropertyDescriptor(
          window.HTMLTextAreaElement.prototype, 'value');
        if (setter && setter.set) setter.set.call(composer, text);
        else composer.value = text;
      } else {
        var selection = window.getSelection();
        var range = document.createRange();
        range.selectNodeContents(composer);
        selection.removeAllRanges();
        selection.addRange(range);
        var done = false;
        try {
          done = text
            ? document.execCommand('insertText', false, text)
            : document.execCommand('delete', false, null);
        } catch (e) { done = false; }
        if (!done) composer.textContent = text;
      }
      composer.dispatchEvent(new Event('input', { bubbles: true }));
      composer.dispatchEvent(new Event('change', { bubbles: true }));
    } finally {
      setTimeout(function () { applying = false; }, 50);
    }
  };
  window.__telegramCloneType = function (text) {
    if (!isTelegram()) return false;
    var composer = findComposer();
    if (!composer) return false;
    text = String(text == null ? '' : text);
    if (composerText(composer) === normalize(text)) return true;
    sendToken += 1;
    setComposerText(composer, text);
    return true;
  };
  var SEND_SELECTORS = [
    'button.btn-send:not(.record)',
    '.btn-send:not(.record)',
    'button.send.main-button:not(.record)',
    'button.send:not(.record)',
    '.Button.send:not(.record)',
    'button[aria-label="Send message"]:not(.record)',
    'button[aria-label="Send"]:not(.record)',
    'button[title="Send message"]:not(.record)',
    'button[title="Send"]:not(.record)'
  ];
  var isRecordButton = function (el) {
    if (!el) return true;
    if (el.classList && el.classList.contains('record')) return true;
    var label = ((el.getAttribute('aria-label') || '') + ' ' +
      (el.getAttribute('title') || '')).toLowerCase();
    return label.indexOf('record') !== -1 ||
      label.indexOf('voice') !== -1 ||
      label.indexOf('microphone') !== -1 ||
      label.indexOf('gravar') !== -1;
  };
  var findSendButton = function () {
    for (var i = 0; i < SEND_SELECTORS.length; i++) {
      var el = document.querySelector(SEND_SELECTORS[i]);
      if (visible(el) && !isRecordButton(el)) return el;
    }
    var composer = findComposer();
    if (!composer) return null;
    var scope = composer;
    for (var level = 0; level < 6 && scope; level += 1) {
      var buttons = Array.prototype.slice.call(
        scope.querySelectorAll('button, [role="button"]')).filter(visible);
      for (var j = buttons.length - 1; j >= 0; j--) {
        var label = ((buttons[j].getAttribute('aria-label') || '') + ' ' +
          (buttons[j].getAttribute('title') || '')).toLowerCase();
        if ((label.indexOf('send') !== -1 ||
             label.indexOf('enviar') !== -1) &&
            !isRecordButton(buttons[j])) {
          return buttons[j];
        }
      }
      scope = scope.parentElement;
    }
    return null;
  };
  var pressEnter = function (composer) {
    composer.focus();
    composer.dispatchEvent(new KeyboardEvent('keydown', {
      key: 'Enter', code: 'Enter', keyCode: 13, bubbles: true, cancelable: true
    }));
    composer.dispatchEvent(new KeyboardEvent('keyup', {
      key: 'Enter', code: 'Enter', keyCode: 13, bubbles: true, cancelable: true
    }));
  };
  var lastSentText = '';
  window.__telegramCloneSend = function (text) {
    if (!isTelegram()) return false;
    var composer = findComposer();
    if (!composer) return false;
    if (text != null && composerText(composer) !== normalize(String(text))) {
      setComposerText(composer, String(text));
    }
    lastSentText = composerText(composer);
    if (!lastSentText) return false;
    var target = lastSentText;
    var token = ++sendToken;
    var deadline = Date.now() + 3000;
    var tryOnce = function () {
      if (token !== sendToken) return;
      var current = findComposer() || composer;
      if (composerText(current) !== target) return;
      var button = findSendButton();
      if (button && !isRecordButton(button)) {
        button.click();
        return;
      }
      if (Date.now() < deadline) {
        setTimeout(tryOnce, 100);
        return;
      }
      if (composerText(current) === target) pressEnter(current);
    };
    tryOnce();
    return true;
  };
  document.addEventListener('input', function (e) {
    if (applying || !isTelegram()) return;
    var composer = findComposer();
    if (composer && (e.target === composer || composer.contains(e.target))) {
      post('telegram_typed', composerText(composer));
    }
  }, true);
  var messageText = function (bubble, selectors) {
    var el = null;
    for (var i = 0; i < selectors.length && !el; i++) {
      el = bubble.querySelector(selectors[i]);
    }
    var node = (el || bubble).cloneNode(true);
    Array.prototype.slice.call(node.querySelectorAll(
      '.time, .time-inner, .message-meta, .MessageMeta, .reactions,' +
      ' .message-reactions, .bubble-tail, .peer-title, .message-title'
    )).forEach(function (meta) { meta.remove(); });
    return normalize(node.innerText || node.textContent || '');
  };
  var findOwnEcho = function () {
    if (!lastSentText) return null;
    var own = Array.prototype.slice.call(document.querySelectorAll(
      '.bubbles .bubble.is-out:not(.is-service), #MiddleColumn .Message.own:not(.service), .Message.own:not(.service)'));
    for (var i = own.length - 1; i >= 0; i--) {
      var text = messageText(own[i], ['.translatable-message', '.message', '.text-content', '.message-content']);
      if (text && text === lastSentText) {
        var id = own[i].getAttribute('data-mid') || own[i].getAttribute('data-message-id') || own[i].id || '';
        return { text: text, key: id ? 'own:' + id : 'own:' + own.length + ':' + hashText(text) };
      }
    }
    return null;
  };
  var findLastIncoming = function () {
    var groups = [
      { bubbles: '.bubbles .bubble.is-in:not(.is-service), .bubble.is-in:not(.is-service)',
        text: ['.translatable-message', '.message'] },
      { bubbles: '#MiddleColumn .Message:not(.own):not(.service), .messages-container .Message:not(.own):not(.service), .Message:not(.own):not(.service)',
        text: ['.text-content', '.message-content'] }
    ];
    for (var g = 0; g < groups.length; g++) {
      var bubbles = Array.prototype.slice.call(
        document.querySelectorAll(groups[g].bubbles));
      if (!bubbles.length) continue;
      for (var i = bubbles.length - 1; i >= 0; i--) {
        if (bubbles[i].classList &&
            (bubbles[i].classList.contains('is-service') ||
             bubbles[i].classList.contains('service'))) continue;
        var text = messageText(bubbles[i], groups[g].text);
        if (!text) continue;
        var id = bubbles[i].getAttribute('data-mid') ||
          bubbles[i].getAttribute('data-message-id') ||
          bubbles[i].id || '';
        return {
          text: text,
          key: id ? 'id:' + id : 'n:' + bubbles.length + ':' + hashText(text)
        };
      }
      return { text: '', key: '' };
    }
    return { text: '', key: '' };
  };
  var chatKey = function () {
    try { return location.pathname + location.hash; } catch (e) { return ''; }
  };
  var lastChatKey = chatKey();
  var switchAt = Date.now();
  var baselined = false;
  var lastPostedKey = '';
  var lastPostedText = '';
  var pendingKey = '';
  var pendingText = '';
  var pendingToken = 0;
  var stableTimer = null;
  var scan = function () {
    if (!isTelegram()) return;
    var key = chatKey();
    var found = findOwnEcho() || findLastIncoming();
    if (!baselined || key !== lastChatKey) {
      if (key !== lastChatKey) {
        lastChatKey = key;
        switchAt = Date.now();
        baselined = false;
      }
      if (Date.now() - switchAt < 2000) return;
      if (!found.key && !findComposer()) return;
      baselined = true;
      lastPostedKey = found.key;
      lastPostedText = found.text;
      pendingKey = '';
      pendingText = '';
      pendingToken += 1;
      try { clearTimeout(stableTimer); } catch (e) {}
      return;
    }
    if (!found.text) return;
    if (found.key === lastPostedKey && found.text === lastPostedText) return;
    if (found.key === pendingKey && found.text === pendingText) return;
    pendingKey = found.key;
    pendingText = found.text;
    var token = ++pendingToken;
    clearTimeout(stableTimer);
    stableTimer = setTimeout(function () {
      if (token !== pendingToken) return;
      lastPostedKey = pendingKey;
      lastPostedText = pendingText;
      var out = pendingText;
      pendingKey = '';
      pendingText = '';
      if (out === lastSentText) lastSentText = '';
      post('telegram_response', out);
    }, 1000);
  };
  setInterval(scan, 1000);
})();