// What Pilot's own browser runs in each page, in a world of its own that the page can't reach
// (native/pilot_browser.m): it lists what is on the page for the model, as the Accessibility API
// does for a Mac window, and presses, types and scrolls through the page's own events. The
// mouse and the keyboard are never used. pilot/browser.uni turns what `look` gives into a
// `Screen`, and says what may be pressed before it asks for it.
//
// A page can write anything it likes, so nothing here is trusted by Pilot: names are only words
// for the model, and the facts that decide what is refused (a form's method, a field's kind) are
// read from the elements themselves at the moment of the press.
(() => {
  'use strict';
  if (globalThis.pilotPage) return;

  /** The most elements given, and the most looked at to find them. */
  const MOST = 1500, VISITED = 12000;
  /** The longest text of one element. */
  const LONG = 3000;

  const numbers = new WeakMap(), elements = new Map();
  let last = 0;

  /** When something was last done here, and when the page last put new parts in: just after a press
   *  it is still at work, though it has long loaded, and what it lists is about to change. */
  let did = -1e9, grew = -1e9;
  new MutationObserver((all) => {
    let n = 0;
    for (const m of all) n += m.addedNodes.length;
    if (n > 2) grew = performance.now();
  }).observe(document, { childList: true, subtree: true });
  const settling = () => {
    const now = performance.now();
    if (now - did > 1500) return false;
    return grew > did ? now - grew < 200 : now - did < 350;
  };

  const number = (el) => {
    let n = numbers.get(el);
    if (!n) {
      n = ++last;
      numbers.set(el, n);
      elements.set(n, new WeakRef(el));
      if (last % 4000 === 0) for (const [k, ref] of elements) if (!ref.deref()?.isConnected) elements.delete(k);
    }
    return n;
  };
  const element = (n) => {
    const el = elements.get(n)?.deref();
    return el && el.isConnected ? el : null;
  };

  const tidy = (t) => (t || '').replace(/[\s\u00a0\u200b]+/g, ' ').trim();
  const cut = (t) => (t.length > LONG ? t.slice(0, LONG) + '…' : t);
  const tag = (el) => el.localName;
  const attr = (el, name) => el.getAttribute(name) || '';

  /** Whether the element, by itself, is shown. */
  const shown = (el) => {
    if (el.checkVisibility) return el.checkVisibility({ visibilityProperty: true, contentVisibilityAuto: false });
    const s = getComputedStyle(el);
    return s.display !== 'none' && s.visibility === 'visible';
  };

  const SKIPPED = new Set(['script', 'style', 'noscript', 'template', 'head', 'meta', 'link', 'title', 'svg', 'canvas', 'video', 'audio', 'object', 'embed', 'picture', 'source', 'track', 'map', 'datalist']);
  const INLINE = new Set(['a', 'abbr', 'b', 'bdi', 'bdo', 'br', 'cite', 'code', 'data', 'del', 'dfn', 'em', 'font', 'i', 'img', 'ins', 'kbd', 'label', 'mark', 'q', 's', 'samp', 'small', 'span', 'strong', 'sub', 'sup', 'svg', 'time', 'tt', 'u', 'var', 'wbr', 'button', 'input', 'select']);

  /** What an element is, as Pilot's outline names roles; '' for one that is only a box. */
  const roleOf = (el) => {
    const t = tag(el), r = attr(el, 'role').split(' ')[0].toLowerCase();
    if (t === 'input') {
      const k = el.type;
      if (k === 'hidden') return '';
      if (k === 'checkbox') return 'checkbox';
      if (k === 'radio') return 'radio';
      if (k === 'submit' || k === 'button' || k === 'reset' || k === 'image') return 'button';
      if (k === 'password') return 'password field';
      if (k === 'range') return 'slider';
      if (k === 'file') return 'file button';
      return 'field';
    }
    if (t === 'textarea') return 'text area';
    if (t === 'select') return 'popup';
    if (t === 'iframe') return 'frame';
    if (el.isContentEditable && !el.parentElement?.isContentEditable) return 'text area';
    switch (r) {
      case 'button': return 'button';
      case 'link': return 'link';
      case 'checkbox': case 'switch': case 'menuitemcheckbox': return 'checkbox';
      case 'radio': case 'menuitemradio': return 'radio';
      case 'tab': return 'tab';
      case 'option': return 'option';
      case 'menuitem': return 'menu item';
      case 'combobox': return 'combo box';
      case 'searchbox': case 'textbox': return 'field';
      case 'slider': return 'slider';
      case 'heading': return 'heading';
      case 'img': return 'image';
      case 'dialog': case 'alertdialog': return 'dialog';
      case 'row': return 'row';
      case 'treeitem': return 'row';
    }
    if (t === 'a' && el.hasAttribute('href')) return 'link';
    if (t === 'button') return 'button';
    if (t === 'summary') return 'button';
    if (t === 'dialog') return 'dialog';
    if (/^h[1-6]$/.test(t)) return 'heading';
    if (t === 'img') return 'image';
    if (t === 'tr') return 'row';
    if (t === 'nav') return 'navigation';
    return '';
  };

  const PRESSED = new Set(['link', 'button', 'checkbox', 'radio', 'tab', 'option', 'menu item', 'popup', 'field', 'password field', 'text area', 'combo box', 'slider', 'file button']);

  /** The words an element shows, its own and those in it. */
  const words = (el) => tidy(el.innerText ?? el.textContent);

  const byIds = (el, ids) => tidy(ids.split(/\s+/).map((id) => el.getRootNode().getElementById?.(id)).filter(Boolean).map((x) => x.textContent).join(' '));

  /** What an element is called, as a screen reader would say it. */
  const nameOf = (el, role) => {
    const by = attr(el, 'aria-labelledby');
    if (by) {
      const t = byIds(el, by);
      if (t) return t;
    }
    const label = tidy(attr(el, 'aria-label'));
    if (label) return label;
    const t = tag(el);
    if (t === 'input' && (el.type === 'submit' || el.type === 'button' || el.type === 'reset')) return tidy(el.value) || (el.type === 'submit' ? 'Submit' : '');
    if (t === 'img' || (t === 'input' && el.type === 'image')) return tidy(attr(el, 'alt') || attr(el, 'title'));
    if (t === 'iframe') return tidy(attr(el, 'title'));
    if (t === 'input' || t === 'textarea' || t === 'select') {
      const from = [...(el.labels || [])].map((l) => {
        const c = l.cloneNode(true);
        for (const x of c.querySelectorAll('select,textarea,input,script,style')) x.remove();
        return tidy(c.textContent);
      }).filter(Boolean).join(' ');
      return from || tidy(attr(el, 'placeholder') || attr(el, 'title') || attr(el, 'name'));
    }
    if (role === 'text area' || role === 'combo box' || role === 'dialog' || role === 'navigation') {
      return tidy(attr(el, 'placeholder') || attr(el, 'aria-placeholder') || attr(el, 'title'));
    }
    const own = words(el);
    if (own) return own;
    const image = el.querySelector('img[alt]:not([alt=""]), [aria-label], svg title');
    if (image) return tidy(attr(image, 'alt') || attr(image, 'aria-label') || image.textContent);
    return tidy(attr(el, 'title'));
  };

  const valueOf = (el, role) => {
    switch (role) {
      case 'password field': return el.value ? '••••' : '';
      case 'field': case 'text area': case 'slider': case 'combo box':
        return tidy('value' in el ? String(el.value ?? '') : role === 'slider' ? attr(el, 'aria-valuenow') : words(el));
      case 'popup': return tidy([...el.selectedOptions].map((o) => o.textContent).join(', '));
      case 'checkbox': case 'radio':
        return ('checked' in el ? el.checked : attr(el, 'aria-checked') === 'true') ? 'on' : 'off';
      case 'tab': case 'option': return attr(el, 'aria-selected') === 'true' ? 'selected' : '';
      case 'button': {
        const open = attr(el, 'aria-expanded');
        return open === 'true' ? 'open' : open === 'false' ? 'closed' : attr(el, 'aria-pressed') === 'true' ? 'on' : '';
      }
    }
    return '';
  };

  /** The form's own button, which Return in a field of it presses. */
  const formButton = (form) => [...form.elements].find((b) => !b.disabled && (b.type === 'submit' || b.type === 'image'));

  const SEARCHING = /(^|[^a-z])(search|find|query|filter|lookup|suche|buscar|recherche|cerca|zoek|sok|søk)([^a-z]|$)/i;

  /** A "+" or "−" by its name, and whether the "+" only counts how many are asked about: a "−" and a
   *  number stand beside it, and the page isn't an order. One by itself puts a dish in a basket. */
  const MORE = /^(button )?(\+|＋|plus|add|add one|increase|increment|increase quantity|erhöhen|hinzufügen|augmenter|ajouter|aumentar|añadir|agregar|adicionar|aumenta|aggiungi|verhogen|toevoegen)( button)?$/i;
  const LESS = /(^|\s)(-|−|–|minus|less|decrease|decrement|remove|reduce|verringern|diminuer|disminuir|diminuir|diminuisci|verlagen)(\s|$)/i;
  const ONE_LESS = /^(button )?(-|−|–|minus|decrease|decrement|decrease quantity|verringern|diminuer|disminuir|diminuir|diminuisci|verlagen)( button)?$/i;
  const ORDER = /(^|[/._-])(cart|basket|bag|trolley|checkout|order|orders|warenkorb|kasse|panier|commande|carrito|cesta|pedido|carrinho|carrello|cassa|ordine|winkelwagen|winkelmand|bestelling)([/._-]|$)/i;
  const counts = (el) => {
    if (ORDER.test(location.pathname)) return false;
    for (let box = el.parentElement, up = 0; box && up < 4; box = box.parentElement, up++) {
      const buttons = [...box.querySelectorAll('button, [role="button"], input[type="button"]')];
      // Further out than its own pair is another's.
      if (buttons.length > 3 || buttons.some((b) => b !== el && MORE.test(nameOf(b, 'button')))) return false;
      const less = buttons.some((b) => b !== el && LESS.test(nameOf(b, 'button')));
      const number = /(^|\s)\d{1,3}(\s|$)/.test(words(box)) || [...box.querySelectorAll('input')].some((i) => /^\d{1,3}$/.test(i.value));
      if (less && number) return true;
    }
    return false;
  };

  /** What decides whether Pilot may press or type into an element (`browser.refusal`). */
  const factsOf = (el, role) => {
    const f = {};
    const t = tag(el), form = el.form || el.closest?.('form');
    if (t === 'input') {
      f.type = el.type;
      const ac = attr(el, 'autocomplete').toLowerCase();
      if (ac && ac !== 'off' && ac !== 'on') f.fills = ac;
    }
    const search = el.type === 'search' || attr(el, 'role') === 'searchbox' || !!el.closest?.('[role="search"], search') ||
      SEARCHING.test([attr(el, 'name'), attr(el, 'id'), attr(el, 'aria-label'), attr(el, 'placeholder')].join(' ').replace(/([a-z])([A-Z])/g, '$1 $2').replace(/[_-]/g, ' '));
    if (search) f.search = true;
    if (form) {
      f.form = (attr(form, 'method') || 'get').toLowerCase();
      const b = formButton(form);
      if (attr(form, 'role') === 'search' || SEARCHING.test([attr(form, 'action'), attr(form, 'id'), attr(form, 'aria-label'), attr(form, 'class')].join(' ').replace(/[/_.-]/g, ' '))) f.search = true;
      if (form.querySelector('input[type="password"]')) f.secret = true;
      const submits = (t === 'button' && (el.type || 'submit') === 'submit') || (t === 'input' && (el.type === 'submit' || el.type === 'image'));
      if (submits) f.submits = true;
      if (b) f.sends = nameOf(b, 'button').slice(0, 80);
    }
    if (t === 'a' && el.hasAttribute('download')) f.download = true;
    if (role === 'button' && !el.hasAttribute('aria-expanded')) {
      const name = nameOf(el, role);
      if ((MORE.test(name) && !counts(el)) || (ONE_LESS.test(name) && ORDER.test(location.pathname))) f.adds = true;
    }
    if (role === 'text area') f.long = true;
    return f;
  };

  /** What is in front of the page: a dialog, a banner fixed over it. */
  const isOver = (el) => {
    if (roleOf(el) === 'dialog' || attr(el, 'aria-modal') === 'true') return true;
    const s = getComputedStyle(el);
    if (s.position !== 'fixed' && s.position !== 'sticky') return false;
    const r = el.getBoundingClientRect();
    if (s.position === 'sticky' || r.height < 40) return false;
    // A header that stays at the top isn't in the way of anything.
    if (r.top <= 0 && r.height < innerHeight * 0.3 && r.width > innerWidth * 0.8) return false;
    return !!el.querySelector('button, a, [role="button"], input');
  };

  /** Whether everything in a box runs on in lines, as a paragraph does. */
  const runsOn = (el, seen = { n: 0 }) => {
    for (const c of el.children) {
      if (++seen.n > 60) return false;
      if (!INLINE.has(tag(c))) return false;
      if (tag(c) === 'input' || tag(c) === 'select' || tag(c) === 'button') return false;
      const d = getComputedStyle(c).display;
      if (d !== 'none' && d !== 'contents' && !d.startsWith('inline') && tag(c) !== 'br') return false;
      if (c.children.length && !runsOn(c, seen)) return false;
    }
    return true;
  };

  /** A calendar's price is pressed by itself, beside its day ("29", "€43.12"), and the day before it
   *  may have none ("28"): by its price alone it was taken for that one's. It is named with what is
   *  in the same small box ("29 €43.12"), and said to be selected when it or the box is. */
  const PRICE = /[€$£¥]|\d[.,]\d\d\b/;
  const CHOSEN = /(^|[-_\s])(selected|chosen|checked)([-_\s]|$)/i;
  const dayOf = (el, name) => {
    let said = name, chosen = false;
    for (let box = el, up = 0; box && up < 3; box = box.parentElement, up++) {
      const all = words(box);
      if (all.length > 40) break;
      if ([...box.querySelectorAll('*')].filter((x) => x !== el && !el.contains(x) && !x.contains(el) && PRICE.test(words(x))).length) break;
      said = all || said;
      if (CHOSEN.test(attr(box, 'class')) || ['aria-selected', 'aria-pressed', 'aria-checked'].some((a) => attr(box, a) === 'true')) chosen = true;
    }
    return [said, chosen];
  };

  /** The page as a list of elements, in order, those over it first. */
  const look = () => {
    const nodes = [];
    let visited = 0, full = false, signed = false;

    const add = (el, role, name, value, depth, extra) => {
      if (nodes.length >= MOST) {
        full = true;
        return;
      }
      const r = el.getBoundingClientRect();
      nodes.push({
        i: number(el), r: role, n: cut(name), v: cut(value), d: depth,
        x: Math.round(r.x), y: Math.round(r.y), w: Math.round(r.width), h: Math.round(r.height),
        ...(extra || {}),
      });
    };

    const walk = (el, depth, pointed) => {
      if (full || ++visited > VISITED) {
        full = true;
        return;
      }
      const t = tag(el);
      if (SKIPPED.has(t) || el.id === 'pilot-mark') return;
      if (t !== 'body' && !shown(el)) {
        // A box that is itself hidden can hold one that is shown, and `display: contents` has no box.
        if (getComputedStyle(el).display !== 'contents' && !(el.checkVisibility && getComputedStyle(el).visibility !== 'visible' && getComputedStyle(el).display !== 'none')) return;
        for (const c of el.children) walk(c, depth, pointed);
        return;
      }
      if (attr(el, 'aria-hidden') === 'true' && !el.querySelector('a, button, input, select, textarea')) return;
      if (over.includes(el) && depth > 1) return;
      let role = roleOf(el);
      // A box that is pressed though nothing says so, but for the hand the pointer turns into.
      const hand = !role && t !== 'body' && t !== 'label' && getComputedStyle(el).cursor === 'pointer';
      if (hand && !pointed && !el.querySelector('a[href], button, input, select, textarea, [role="button"], [role="link"]') && words(el).length > 0 && words(el).length < 200) role = 'button';

      if (role === 'row') {
        const cells = [...el.children].map(words).filter(Boolean);
        const said = cells.length > 1 ? cells.join(' | ') : words(el);
        if (said) add(el, 'row', said, '', depth);
        for (const c of el.querySelectorAll('a[href], button, input, select, textarea, [role="button"], [role="link"], [role="checkbox"]')) {
          if (shown(c)) one(c, roleOf(c) || 'button', depth + 1);
        }
        return;
      }
      if (role === 'frame') {
        // A frame of the same site is read as part of the page; one of another can't be.
        let inside = null;
        try { inside = el.contentDocument?.body; } catch (_) { /* another site's */ }
        const r = el.getBoundingClientRect();
        if (inside && inside.childElementCount) for (const c of inside.children) walk(c, depth, false);
        else if (r.width > 120 && r.height > 80) add(el, 'frame', nameOf(el, role) || 'a part of the page from another site', "it can't be read here", depth);
        return;
      }
      if (role === 'heading' || role === 'image') {
        const name = nameOf(el, role);
        const links = [...el.querySelectorAll('a[href]')];
        if (role === 'heading' && links.length === 1 && words(links[0]) === name) one(links[0], 'link', depth, 'heading');
        else if (name) {
          add(el, role, name, '', depth);
          for (const l of links) one(l, 'link', depth + 1);
        }
        return;
      }
      if (role && PRESSED.has(role)) {
        one(el, role, depth);
        if (role === 'text area' || role === 'combo box' || role === 'popup') return;
        // A card that is one link keeps what is in it that is pressed by itself.
        if (role === 'link' || role === 'button' || role === 'option') {
          for (const c of el.querySelectorAll('button, input, select, a[href], [role="button"], [role="checkbox"]')) if (shown(c)) one(c, roleOf(c) || 'button', depth + 1);
        }
        return;
      }
      let d = depth;
      if (role === 'dialog' || role === 'navigation') {
        add(el, role, nameOf(el, role), '', depth);
        d = depth + 1;
      }
      const kids = el.shadowRoot ? [...el.shadowRoot.children, ...el.children] : [...el.children];
      if (t === 'slot') kids.push(...el.assignedElements());
      // A paragraph is one text, whatever is bold or linked in it; its links come after it.
      const own = [...el.childNodes].some((c) => c.nodeType === 3 && tidy(c.data));
      if (own && !el.shadowRoot && runsOn(el)) {
        const said = words(el);
        const links = [...el.querySelectorAll('a[href], [role="link"], [role="button"]')].filter(shown);
        if (links.length === 1 && words(links[0]) === said) {
          one(links[0], roleOf(links[0]) || 'link', d);
          return;
        }
        if (said) add(el, 'text', said, '', d);
        for (const l of links) one(l, roleOf(l) || 'link', d + 1);
        return;
      }
      if (!el.shadowRoot && own) {
        // Words beside boxes: each run of them is a text.
        for (const c of el.childNodes) {
          if (c.nodeType === 3 && tidy(c.data)) {
            // A label's words are its field's name already.
            if (!(t === 'label' && el.control)) add(el, 'text', tidy(c.data), '', d);
          } else if (c.nodeType === 1) walk(c, d, pointed || hand);
        }
        return;
      }
      for (const c of kids) walk(c, d, pointed || hand);
    };

    /** One element that is pressed or typed into. */
    const one = (el, role, depth, as) => {
      let name = nameOf(el, role), chosen = false;
      if (role === 'button' && name.length <= 20 && PRICE.test(name)) [name, chosen] = dayOf(el, name);
      if (/^\s*(log|sign)[\s-]?(out|off)\s*$/i.test(name)) signed = true;
      const value = valueOf(el, role) || (chosen ? 'selected' : '');
      if (!name && !value && role !== 'field' && role !== 'text area') return;
      const extra = { f: factsOf(el, role) };
      if (role === 'link' && el.href) extra.u = String(el.href).slice(0, 2000);
      if (role === 'popup') extra.o = [...el.options].slice(0, 60).map((o) => tidy(o.textContent)).filter(Boolean);
      if (el.disabled || attr(el, 'aria-disabled') === 'true') extra.off = true;
      if (document.activeElement === el) extra.focus = true;
      if (as) extra.as = as;
      add(el, role, name, value, depth, extra);
    };

    const body = document.body;
    const over = [];
    if (body) {
      for (const el of body.querySelectorAll('dialog[open], [role="dialog"], [role="alertdialog"], [aria-modal="true"], body > div, body > aside, body > section, body > div > div')) {
        if (over.length < 4 && shown(el) && !over.some((o) => o.contains(el)) && isOver(el)) over.push(el);
      }
      for (const el of over) {
        if (nodes.length >= MOST / 2) break;
        const at = nodes.length;
        if (roleOf(el) !== 'dialog') add(el, 'dialog', nameOf(el, 'dialog'), 'over the page', 1);
        walk(el, 1, false);
        if (nodes.length === at) continue;
      }
      for (const c of body.children) if (!over.includes(c)) walk(c, 1, false);
      if ([...body.childNodes].some((c) => c.nodeType === 3 && tidy(c.data)) && !nodes.length) add(body, 'text', words(body), '', 1);
    }
    const s = document.scrollingElement || document.documentElement;
    return JSON.stringify({
      url: location.href, title: tidy(document.title), busy: document.readyState === 'loading' || settling(),
      signed, full, nodes, turned: turned(),
      width: innerWidth, height: innerHeight, top: Math.round(s?.scrollTop || 0), tall: Math.round(s?.scrollHeight || 0),
    });
  };

  /** Whether the page is a check for robots, or a refusal, in place of what was asked for. Pilot
   *  leaves such a page (`browser.TURNED`): nothing here answers one. A whole page with a form that
   *  has such a box in it isn't one, so only a short page is. */
  const TURNED = /\b(verify|verifying|confirm|prove|make sure|check(ing)?)\b.{0,40}\b(human|robot|bot)\b|\b(are|you're|you are) (you )?(not )?(a )?(human|robot)\b|robot or human|unusual traffic|automated (requests|queries|access)|select (any|all|the|\d+).{0,30}\b(tiles|images|squares|pictures)|access denied|request (was )?blocked|you have been blocked|pardon our interruption|attention required|just a moment|(kein|ein) roboter|sind sie ein mensch|zugriff verweigert|pas un robot|êtes(-| )vous (un )?humain|accès refusé|no (soy|eres) un robot|acceso denegado/i;
  const CHECKS = '[id^="sec-if-cpt"], [id^="sec-cpt"], #px-captcha, #challenge-form, #challenge-running, #cf-challenge-running, #captcha-container, #ddv1-captcha-container, form#captcha-form, ' +
    ['challenges.cloudflare.com', 'captcha-delivery.com', 'hcaptcha.com/captcha', '/recaptcha/api2/bframe', '/recaptcha/enterprise/bframe', 'arkoselabs.com', 'geetest.com', 'awswaf.com'].map((s) => `iframe[src*="${s}"]`).join(', ');
  const turned = () => {
    const body = document.body;
    if (!body) return false;
    const said = words(body);
    if (said.length > 1200 || body.querySelectorAll('a[href]').length > 15) return false;
    if (TURNED.test(document.title) || TURNED.test(said)) return true;
    return said.length < 400 && [...body.querySelectorAll(CHECKS)].some(shown);
  };

  const setValue = (el, text) => {
    if (el.isContentEditable) {
      el.focus();
      getSelection().selectAllChildren(el);
      if (!document.execCommand('insertText', false, text)) el.textContent = text;
      el.dispatchEvent(new InputEvent('input', { bubbles: true, inputType: 'insertText', data: text }));
      return;
    }
    // Through the element's own setter, which a page's framework (React) watches.
    const proto = el instanceof HTMLTextAreaElement ? HTMLTextAreaElement.prototype : el instanceof HTMLSelectElement ? HTMLSelectElement.prototype : HTMLInputElement.prototype;
    Object.getOwnPropertyDescriptor(proto, 'value').set.call(el, text);
    el.dispatchEvent(new InputEvent('input', { bubbles: true, inputType: 'insertText', data: text }));
    el.dispatchEvent(new Event('change', { bubbles: true }));
  };

  const CODES = { return: ['Enter', 13], enter: ['Enter', 13], escape: ['Escape', 27], esc: ['Escape', 27], tab: ['Tab', 9], space: [' ', 32], up: ['ArrowUp', 38], down: ['ArrowDown', 40], left: ['ArrowLeft', 37], right: ['ArrowRight', 39] };

  const active = () => {
    let el = document.activeElement;
    while (el?.shadowRoot?.activeElement) el = el.shadowRoot.activeElement;
    return el || document.body;
  };

  const key = (name) => {
    const el = active(), [k, code] = CODES[name] || [name, 0];
    const send = (type) => el.dispatchEvent(new KeyboardEvent(type, { key: k, code: k === ' ' ? 'Space' : k, keyCode: code, which: code, bubbles: true, cancelable: true, composed: true }));
    const goes = send('keydown') && (k !== 'Enter' || send('keypress'));
    if (goes && k === 'Enter' && el.form && tag(el) === 'input') {
      const b = formButton(el.form);
      if (b) b.click();
      else el.form.requestSubmit();
    }
    send('keyup');
  };

  const press = (el) => {
    el.scrollIntoView({ block: 'center', inline: 'nearest', behavior: 'instant' });
    // A link to a new window opens here: there is only this one.
    const a = el.closest?.('a[target]');
    if (a) a.removeAttribute('target');
    const r = el.getBoundingClientRect();
    const at = { bubbles: true, cancelable: true, composed: true, view: window, clientX: r.x + r.width / 2, clientY: r.y + r.height / 2, button: 0 };
    const mouse = (type, more) => el.dispatchEvent(new (type.startsWith('pointer') ? PointerEvent : MouseEvent)(type, { ...at, ...(type.startsWith('pointer') ? { pointerId: 1, pointerType: 'mouse', isPrimary: true } : {}), ...more }));
    mouse('pointerover');
    mouse('mouseover');
    mouse('pointermove');
    mouse('mousemove');
    mouse('pointerdown', { buttons: 1 });
    mouse('mousedown', { buttons: 1 });
    if (el.focus) el.focus({ preventScroll: true });
    mouse('pointerup');
    mouse('mouseup');
    el.click ? el.click() : mouse('click');
  };

  /** Does one thing. Gives '' when it was done, or why not, for the model. */
  const act = (n, op, text) => {
    const el = n ? element(n) : null;
    if (n && !el) return 'it is no longer on the page';
    switch (op) {
      case 'press':
        if (el.disabled) return 'it is disabled';
        did = performance.now();
        press(el);
        return '';
      case 'type': {
        const to = el || active();
        if (tag(to) === 'select') {
          const want = tidy(text).toLowerCase();
          const all = [...to.options], o = all.find((x) => tidy(x.textContent).toLowerCase() === want) || all.find((x) => tidy(x.textContent).toLowerCase().includes(want));
          if (!o) return `it has no choice “${text}”. It has: ${all.slice(0, 40).map((x) => tidy(x.textContent)).filter(Boolean).join(', ')}`;
          did = performance.now();
          setValue(to, o.value);
          return '';
        }
        // The box may be a wrapper around the field.
        const field = to.matches?.('input, textarea') || to.isContentEditable ? to : to.querySelector?.('input, textarea, [contenteditable="true"]');
        if (!field) return 'nothing can be typed there';
        if (field.disabled || field.readOnly) return "it can't be changed";
        field.scrollIntoView({ block: 'center', behavior: 'instant' });
        field.focus({ preventScroll: true });
        did = performance.now();
        if (field.type === 'range' || field.type === 'number' || field.type === 'date' || !field.value) {
          setValue(field, text);
        } else {
          setValue(field, '');
          setValue(field, text);
        }
        return '';
      }
      case 'key':
        did = performance.now();
        key(text);
        return '';
      case 'scroll': {
        const by = Number(text) || 0;
        let box = el;
        while (box && box !== document.body && !(box.scrollHeight > box.clientHeight + 4 && /auto|scroll|overlay/.test(getComputedStyle(box).overflowY))) box = box.parentElement;
        if (!box || box === document.body) box = document.scrollingElement;
        const before = box.scrollTop;
        box.scrollBy({ top: by, behavior: 'instant' });
        if (box.scrollTop === before && !el) {
          // A page whose own box scrolls, rather than the page.
          const inner = [...document.querySelectorAll('main, [role="main"], div, section')].find((x) => x.scrollHeight > x.clientHeight + 200 && x.clientHeight > innerHeight * 0.4 && /auto|scroll|overlay/.test(getComputedStyle(x).overflowY));
          if (inner) inner.scrollBy({ top: by, behavior: 'instant' });
        }
        return '';
      }
    }
    return 'that is not something it can do';
  };

  /** What is at a point of the page's picture: the thing that a press there presses. */
  const at = (x, y) => {
    let el = document.elementFromPoint(x, y);
    while (el?.shadowRoot) {
      const inner = el.shadowRoot.elementFromPoint(x, y);
      if (!inner || inner === el) break;
      el = inner;
    }
    if (!el) return 'null';
    const up = el.closest('a[href], button, input, select, textarea, [role="button"], [role="link"], [role="checkbox"], [role="tab"], [role="option"], [role="menuitem"], label, summary') || el;
    const role = roleOf(up) || (up === el && getComputedStyle(el).cursor !== 'pointer' ? 'text' : 'button');
    return JSON.stringify({ i: number(up), r: role, n: nameOf(up, role).slice(0, 200), v: '', d: 1, f: factsOf(up, role), ...(up.href ? { u: String(up.href) } : {}) });
  };

  globalThis.pilotPage = { look, act, at };
})();
