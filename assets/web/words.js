// Pilot's replies are Markdown. This turns one into elements, never into HTML text: whatever a
// reply holds, it can only be words, never part of the page.

export function h(tag, props = {}, ...kids) {
  const el = document.createElement(tag);
  for (const [k, v] of Object.entries(props || {})) {
    if (v === undefined || v === null || v === false) continue;
    if (k === 'class') el.className = v;
    else if (k.startsWith('on')) el.addEventListener(k.slice(2), v);
    else if (k === 'style') for (const [n, x] of Object.entries(v)) el.style.setProperty(n, x);
    else if (k in el && k !== 'list' && k !== 'form') el[k] = v;
    else el.setAttribute(k, v === true ? '' : v);
  }
  el.append(...kids.flat(9).filter((x) => x !== null && x !== undefined && x !== false));
  return el;
}

const ICONS = {
  menu: 'M4 7h16M4 12h16M4 17h10', more: 'M5 12h.01M12 12h.01M19 12h.01', up: 'M12 19V5M5.5 11.5 12 5l6.5 6.5',
  plus: 'M12 5v14M5 12h14', x: 'M6 6l12 12M18 6 6 18', check: 'M5 12.5l4.5 4.5L19 7', chevron: 'M9 6l6 6-6 6', chevdown: 'M6 9l6 6 6-6', down: 'M6 9l6 6 6-6', left: 'M15 6l-6 6 6 6',
  copy: 'M9 9h10v11H9zM5 15V4h10', reply: 'M9 7 4 12l5 5M4 12h10a6 6 0 0 1 6 6', edit: 'M4 20h4L19 9l-4-4L4 16zM13.5 6.5l4 4', retry: 'M20 11a8 8 0 1 0-2.3 5.7M20 5v6h-6',
  branch: 'M6 4v10M6 14a3 3 0 1 0 0 6 3 3 0 0 0 0-6zM18 4a3 3 0 1 0 0 6 3 3 0 0 0 0-6zM18 10c0 4-6 3-11 5.5', file: 'M7 3h7l5 5v13H7zM14 3v5h5', image: 'M4 5h16v14H4zM4 16l5-5 4 4 3-3 4 4M9 9h.01',
  search: 'M11 4a7 7 0 1 0 0 14 7 7 0 0 0 0-14zM16 16l4.5 4.5', pin: 'M9 4h6l-1 6 3 3H7l3-3zM12 13v7', box: 'M4 7h16v3H4zM6 10v9h12v-9M10 13.5h4', folder: 'M3 6h6l2 2h10v11H3z', trash: 'M5 7h14M9 7V4h6v3M7 7l1 13h8l1-13',
  steps: 'M5 6h.01M9 6h10M5 12h.01M9 12h10M5 18h.01M9 18h10', bolt: 'M13 3 5 14h6l-1 7 8-11h-6z', brain: 'M12 5v14M12 6a3 3 0 0 0-5.7 1.2A3.4 3.4 0 0 0 5 13a3.5 3.5 0 0 0 4 5 3 3 0 0 0 3 1M12 6a3 3 0 0 1 5.7 1.2A3.4 3.4 0 0 1 19 13a3.5 3.5 0 0 1-4 5 3 3 0 0 1-3 1', star: 'M12 4l2.5 5.2 5.7.8-4.1 4 1 5.6-5.1-2.7-5.1 2.7 1-5.6-4.1-4 5.7-.8z',
  grow: 'M14 4h6v6M20 4l-7 7M10 20H4v-6M4 20l7-7', shrink: 'M20 10h-6V4M14 10l7-7M4 14h6v6M10 14l-7 7', screen: 'M3 5h18v11H3zM9 20h6M12 16v4',
  share: 'M12 15V4M8 8l4-4 4 4M6 12v8h12v-8', gear: 'M12 9a3 3 0 1 0 0 6 3 3 0 0 0 0-6zM12 3v3M12 18v3M3 12h3M18 12h3M5.6 5.6l2.2 2.2M16.2 16.2l2.2 2.2M5.6 18.4l2.2-2.2M16.2 7.8l2.2-2.2', crew: 'M9 5a3 3 0 1 0 0 6 3 3 0 0 0 0-6zM3 20c0-4 3-6 6-6s6 2 6 6M16 5.5a3 3 0 0 1 0 5.5M17.5 14.5c2 .7 3.5 2.5 3.5 5.5', eye: 'M2.5 12S6 5.5 12 5.5 21.5 12 21.5 12 18 18.5 12 18.5 2.5 12 2.5 12zM12 9.5a2.5 2.5 0 1 0 0 5 2.5 2.5 0 0 0 0-5z', link: 'M10 14a4 4 0 0 0 6 .4l3-3a4 4 0 0 0-5.7-5.7l-1.6 1.6M14 10a4 4 0 0 0-6-.4l-3 3a4 4 0 0 0 5.7 5.7l1.6-1.6', camera: 'M4 8h4l1.5-2.5h5L16 8h4v11H4zM12 10a3.5 3.5 0 1 0 0 7 3.5 3.5 0 0 0 0-7z', play: 'M8 5l11 7-11 7z', stop: 'M7 7h10v10H7z',
  face: 'M4 8V5.5A1.5 1.5 0 0 1 5.5 4H8M16 4h2.500A1.500 1.500 0 0 1 20 5.500V8M20 16v2.500a1.500 1.500 0 0 1-1.500 1.500H16M8 20H5.500A1.500 1.500 0 0 1 4 18.500V16M9 9.500v1M15 9.500v1M12 9.500V13h-1M9 15.500c1.700 1.300 4.300 1.300 6 0',
};

export function icon(name, size = 22) {
  const ns = 'http://www.w3.org/2000/svg', svg = document.createElementNS(ns, 'svg'), p = document.createElementNS(ns, 'path');
  for (const [k, v] of Object.entries({ viewBox: '0 0 24 24', width: size, height: size, fill: 'none', stroke: 'currentColor', 'stroke-width': 1.8, 'stroke-linecap': 'round', 'stroke-linejoin': 'round', 'aria-hidden': 'true' })) svg.setAttribute(k, v);
  p.setAttribute('d', ICONS[name] || '');
  if (name === 'more') svg.setAttribute('stroke-width', 3);
  svg.append(p);
  return svg;
}

/** Black or white, whichever reads better on a colour. */
export function inkOn(hex) {
  const v = [1, 3, 5].map((k) => parseInt(hex.slice(k, k + 2), 16) / 255).map((x) => (x <= 0.03928 ? x / 12.92 : ((x + 0.055) / 1.055) ** 2.4));
  return 0.2126 * v[0] + 0.7152 * v[1] + 0.0722 * v[2] > 0.36 ? '#1d1d1f' : '#ffffff';
}

/** A reply on one line, without its Markdown. */
export const plainWords = (t) => t.replace(/```[\s\S]*?(```|$)/g, ' ').replace(/^\s*(#{1,6}|>|[-*+]|\d+\.)\s+/gm, '').replace(/\[([^\]]*)\]\([^)]*\)/g, '$1').replace(/[*_`~|]/g, '').replace(/\s+/g, ' ').trim();

/** An address a tap may open: the web and mail, nothing that runs. */
export function safeLink(to) {
  try {
    const u = new URL(to);
    return ['http:', 'https:', 'mailto:'].includes(u.protocol) ? u.href : '';
  } catch { return ''; }
}

const anchor = (to, kids) => { const href = safeLink(to); return href ? h('a', { href, target: '_blank', rel: 'noopener noreferrer' }, kids) : h('span', {}, kids); };

const INLINE = /(`+)([^`]|[^`][\s\S]*?[^`])\1(?!`)|\*\*(?=\S)([\s\S]+?)\*\*|__(?=\S)([\s\S]+?)__|~~(?=\S)([\s\S]+?)~~|(?<![\w*])\*(?=[^\s*])([\s\S]*?[^\s*])\*(?![\w*])|(?<!\w)_(?=[^\s_])([\s\S]*?[^\s_])_(?!\w)|!?\[([^\]\n]*)\]\(<?([^)\s>]+)>?(?:\s+"[^"]*")?\)|(https?:\/\/[^\s<>()]+(?:\([^\s<>()]*\)[^\s<>()]*)*)/;

export function inline(text, deep = 0) {
  const out = [];
  let rest = text;
  while (rest) {
    const m = deep < 6 && INLINE.exec(rest);
    if (!m) { out.push(plain(rest)); break; }
    if (m.index) out.push(plain(rest.slice(0, m.index)));
    let used = m[0].length;
    if (m[2] !== undefined) out.push(h('code', {}, m[2].trim() || m[2]));
    else if (m[3] !== undefined || m[4] !== undefined) out.push(h('strong', {}, inline(m[3] ?? m[4], deep + 1)));
    else if (m[5] !== undefined) out.push(h('del', {}, inline(m[5], deep + 1)));
    else if (m[6] !== undefined || m[7] !== undefined) out.push(h('em', {}, inline(m[6] ?? m[7], deep + 1)));
    else if (m[9] !== undefined) out.push(anchor(m[9], inline(m[8] || m[9], deep + 1)));
    else {
      // The full stop after an address ends the sentence, not the address.
      const to = m[10].replace(/[.,;:!?'"]+$/, '');
      used = to.length;
      out.push(anchor(to, [to.replace(/^https?:\/\//, '')]));
    }
    rest = rest.slice(m.index + used);
  }
  return out;
}

function plain(text) {
  const parts = text.replace(/\\([\\`*_{}[\]()#+\-.!|~>])/g, '$1').split('\n');
  return parts.flatMap((p, i) => (i ? [document.createElement('br'), p] : [p]));
}

const WORDS = new Set('and as async await break case catch class const continue def default del do elif else enum export extends final finally fn for foreach from func function global if implements import in interface is lambda let match mut new not of or package pass private protected public pub raise return self static struct super switch this throw try type typeof use var void while with yield true false null None True False nil echo fi then done esac local'.split(' '));
const CODE = /(\/\/[^\n]*|#(?![0-9a-fA-F]{3,8}\b)[^\n]*|--\s[^\n]*|\/\*[\s\S]*?\*\/|<!--[\s\S]*?-->)|("(?:[^"\\\n]|\\.)*"|'(?:[^'\\\n]|\\.)*'|`(?:[^`\\]|\\.)*`)|(\b\d[\w.]*\b)|([A-Za-z_]\w*)/g;

export function code(text, lang) {
  const el = h('code');
  if (/^(text|txt|plain|output)?$/i.test(lang) && lang !== '' || text.length > 40000) { el.textContent = text; return el; }
  let at = 0;
  const marks = lang ? /^(py|python|rb|ruby|sh|bash|zsh|shell|yaml|yml|toml|r|make|makefile|dockerfile|perl)$/i.test(lang) : false;
  for (const m of text.matchAll(CODE)) {
    // # and -- start a comment only in the languages where they do.
    if (m[1] && ((m[1][0] === '#' && !marks) || (m[1].startsWith('--') && !/sql|lua|haskell/i.test(lang)) || (m[1].startsWith('//') && marks))) continue;
    const kind = m[1] ? 'c' : m[2] ? 's' : m[3] ? 'n' : WORDS.has(m[4]) ? 'k' : '';
    if (!kind) continue;
    el.append(text.slice(at, m.index), h('span', { class: kind }, m[0]));
    at = m.index + m[0].length;
  }
  el.append(text.slice(at));
  return el;
}

const FENCE = /^(\s{0,3})(`{3,}|~{3,})\s*([^\s`]*)[^`]*$/, ITEM = /^(\s*)([-*+•]|\d{1,9}[.)])(\s+)(.*)$/, RULE = /^\s{0,3}([-*_])(\s*\1){2,}\s*$/;
const cells = (line) => line.trim().replace(/^\||\|$/g, '').split(/(?<!\\)\|/).map((c) => c.trim().replace(/\\\|/g, '|'));

/** What a code block is, when it is something to look at rather than read. */
function previewOf(text, lang) {
  const l = lang.toLowerCase(), t = text.trim().toLowerCase();
  if (l === 'svg' || t.startsWith('<svg')) return 'picture';
  if (l === 'html' || t.startsWith('<!doctype html') || t.startsWith('<html')) return 'page';
  return '';
}

/** A reply as elements. `copy` is given a code block's text when its button is pressed. */
export function markdown(source, copy, deep = 0) {
  const lines = source.replace(/\r\n?/g, '\n').split('\n'), out = [];
  let i = 0;
  const starts = (l) => FENCE.test(l) || ITEM.test(l) || RULE.test(l) || /^\s{0,3}(#{1,6}\s|>)/.test(l);
  while (i < lines.length) {
    const line = lines[i];
    if (!line.trim()) { i++; continue; }
    let m;
    if ((m = FENCE.exec(line))) {
      const body = [], end = new RegExp(`^\\s{0,3}${m[2][0]}{${m[2].length},}\\s*$`);
      i++;
      while (i < lines.length && !end.test(lines[i])) body.push(lines[i++].replace(new RegExp(`^\\s{0,${m[1].length}}`), ''));
      i++;
      const text = body.join('\n'), lang = m[3];
      out.push(h('figure', { class: 'code' }, h('figcaption', {}, h('span', {}, lang || 'Code'), h('span', { class: 'gap' }), copy.look && previewOf(text, lang) ? h('button', { type: 'button', class: 'mini', onclick: () => copy.look(text, previewOf(text, lang)) }, 'Preview') : null, h('button', { type: 'button', class: 'mini', onclick: (e) => copy(text, e.currentTarget) }, 'Copy')), h('pre', { tabIndex: 0 }, code(text, lang))));
    } else if ((m = /^\s{0,3}(#{1,6})\s+(.*?)\s*#*\s*$/.exec(line))) {
      out.push(h(`h${Math.min(6, m[1].length + 1)}`, {}, inline(m[2])));
      i++;
    } else if (RULE.test(line)) {
      out.push(h('hr'));
      i++;
    } else if (/^\s{0,3}>/.test(line)) {
      const body = [];
      while (i < lines.length && lines[i].trim() && (/^\s{0,3}>/.test(lines[i]) || !starts(lines[i]))) body.push(lines[i++].replace(/^\s{0,3}>\s?/, ''));
      out.push(h('blockquote', {}, deep < 5 ? markdown(body.join('\n'), copy, deep + 1) : body.join('\n')));
    } else if (ITEM.test(line)) {
      const [node, next] = list(lines, i, copy, deep);
      out.push(node);
      i = next;
    } else if (line.includes('|') && i + 1 < lines.length && /^\s*\|?\s*:?-+:?\s*(\|\s*:?-+:?\s*)*\|?\s*$/.test(lines[i + 1]) && lines[i + 1].includes('-') && cells(line).length === cells(lines[i + 1]).length) {
      const head = cells(line), sides = cells(lines[i + 1]).map((c) => (/^:.*:$/.test(c) ? 'center' : /:$/.test(c) ? 'right' : ''));
      i += 2;
      const rows = [];
      while (i < lines.length && lines[i].trim() && lines[i].includes('|')) rows.push(cells(lines[i++]));
      const cell = (tag) => (c, k) => h(tag, { style: sides[k] ? { 'text-align': sides[k] } : {} }, inline(c || ''));
      out.push(h('div', { class: 'table', tabIndex: 0 }, h('table', {}, h('thead', {}, h('tr', {}, head.map(cell('th')))), h('tbody', {}, rows.map((r) => h('tr', {}, head.map((_, k) => cell('td')(r[k], k))))))));
    } else {
      const body = [line];
      i++;
      while (i < lines.length && lines[i].trim() && !starts(lines[i])) body.push(lines[i++]);
      out.push(h('p', {}, inline(body.join('\n').replace(/^\s+/, ''))));
    }
  }
  return out;
}

function list(lines, from, copy, deep) {
  const first = ITEM.exec(lines[from]), indent = first[1].length, ordered = /\d/.test(first[2]);
  const node = h(ordered ? 'ol' : 'ul', ordered ? { start: parseInt(first[2], 10) } : {});
  let i = from;
  while (i < lines.length) {
    const m = ITEM.exec(lines[i]);
    if (!m || m[1].length < indent || m[1].length > indent + 1 || /\d/.test(m[2]) !== ordered) break;
    const inner = [m[4]], width = m[1].length + m[2].length + 1;
    i++;
    while (i < lines.length) {
      const l = lines[i], deeper = l.length - l.trimStart().length;
      if (!l.trim()) { if (i + 1 < lines.length && lines[i + 1].trim() && lines[i + 1].length - lines[i + 1].trimStart().length >= width) { inner.push(''); i++; continue; } break; }
      if (deeper >= width || (deeper > indent + 1 && ITEM.test(l))) inner.push(l.slice(Math.min(deeper, width))); else if (!ITEM.test(l) && !FENCE.test(l) && inner[inner.length - 1]) inner.push(l.trim()); else break;
      i++;
    }
    const task = /^\[([ xX])\]\s+/.exec(inner[0]);
    if (task) inner[0] = inner[0].slice(task[0].length);
    const kids = deep < 8 ? markdown(inner.join('\n'), copy, deep + 1) : [inner.join('\n')];
    // One paragraph alone is the item's own words.
    const body = kids.length && kids[0].tagName === 'P' ? [...kids[0].childNodes, ...kids.slice(1)] : kids;
    node.append(h('li', { class: task ? (task[1] === ' ' ? 'todo' : 'todo done') : '' }, task ? h('span', { class: 'tick', role: 'img', 'aria-label': task[1] === ' ' ? 'To do' : 'Done' }, task[1] === ' ' ? '' : icon('check', 12)) : null, body));
    while (i < lines.length && !lines[i].trim() && i + 1 < lines.length && ITEM.test(lines[i + 1])) i++;
  }
  return [node, i];
}
