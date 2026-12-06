const esc = s => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
marked.use({ renderer: { html(h) { return esc(typeof h === 'string' ? h : h.text); } } });
const ov = document.getElementById('ov'), ovb = document.getElementById('ovb');
let current = null, expanded = -1, scale = 1;
function sizeSvg() {
  const svg = ovb.querySelector('svg'), box = svg && svg.viewBox.baseVal;
  if (!box || !box.width) return null;
  svg.style.width = box.width * scale + 'px';
  svg.style.height = box.height * scale + 'px';
  return svg;
}
function expand(i) {
  const d = current && current.diagrams[i];
  if (!d || !d.svg) { collapse(); return; }
  if (i !== expanded) scale = 1;
  ovb.innerHTML = '<div class="ovin">' + d.svg + '</div>';
  ov.hidden = false;
  expanded = i;
  sizeSvg();
}
function collapse() { ov.hidden = true; ovb.innerHTML = ''; expanded = -1; }
window.pinch = function (amount, x, y) {
  const svg = expanded >= 0 && sizeSvg();
  if (!svg) return;
  const r = svg.getBoundingClientRect(), fx = (x - r.left) / r.width, fy = (y - r.top) / r.height;
  scale = Math.min(Math.max(scale * (1 + amount), 0.2), 4);
  const n = sizeSvg().getBoundingClientRect();
  ov.scrollLeft += n.left + fx * n.width - x;
  ov.scrollTop += n.top + fy * n.height - y;
};
document.addEventListener('click', e => {
  const b = e.target.closest('.expand');
  if (b) expand(+b.dataset.i);
  else if (e.target.closest('#ovx')) collapse();
});
document.addEventListener('keydown', e => { if (e.key === 'Escape' && expanded >= 0) collapse(); });
window.renderDoc = function (doc) {
  current = doc;
  let html = marked.parse(doc.markdown);
  doc.diagrams.forEach((d, i) => {
    const token = '@@PLANTUML-STUDIO-DIAGRAM-' + i + '@@';
    const box = d.svg ? '<div class="diagram"><button class="expand" data-i="' + i + '" title="Expand diagram">⤢</button>' + d.svg + '</div>'
      : d.error ? '<pre class="error">' + esc(d.error) + '</pre>'
      : '<p class="pending">Rendering diagram…</p>';
    html = html.split('<p>' + token + '</p>').join(box).split(token).join(box);
  });
  document.getElementById('c').innerHTML = html;
  decorateCode();
  decorateBlocks();
  buildToc();
  if (expanded >= 0) expand(expanded);
};
window.prepareForPrint = async function (pageHeight) {
  document.documentElement.classList.add('print');
  const images = [...document.querySelectorAll('.diagram svg')].map(svg => {
    const img = new Image();
    img.style.maxHeight = (pageHeight - 60) + 'px';
    img.src = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(new XMLSerializer().serializeToString(svg));
    svg.replaceWith(img);
    return img.decode().catch(() => {});
  });
  await Promise.all(images);
  let shift = 0;
  document.querySelectorAll('.diagram').forEach(d => {
    const r = d.getBoundingClientRect(), used = (r.top + scrollY + shift) % pageHeight;
    if (used + r.height > pageHeight - 10 && r.height < pageHeight) {
      d.style.pageBreakBefore = 'always';
      shift += pageHeight - used;
    }
  });
};
const root = document.documentElement;
const toc = document.createElement('nav'), tocShow = document.createElement('button');
toc.id = 'toc';
toc.innerHTML = '<div class="toc-head"><span>Table of contents</span><button id="tochide" title="Hide outline">Hide ⇥</button></div><div class="toc-list"></div>';
tocShow.id = 'tocshow';
tocShow.textContent = 'Table of contents';
document.body.append(toc, tocShow);
let heads = [], entries = [], links = [], tocQueued = false;
function buildToc() {
  heads = [...document.querySelectorAll('#c h1, #c h2, #c h3')];
  entries = Outline.build(heads.map(h => ({ level: +h.tagName[1], text: h.textContent.trim() })));
  const list = toc.querySelector('.toc-list');
  list.replaceChildren();
  links = entries.map((e, i) => {
    heads[i].id = e.id;
    const a = document.createElement('a');
    a.href = '#' + e.id;
    a.className = 'l' + e.level;
    a.textContent = e.text;
    a.dataset.i = i;
    list.append(a);
    return a;
  });
  root.classList.toggle('has-toc', entries.length >= 2);
  updateToc();
}
function updateToc() {
  tocQueued = false;
  if (!links.length) return;
  const atEnd = innerHeight + scrollY >= document.documentElement.scrollHeight - 2;
  const active = atEnd && scrollY > 0 ? heads.length - 1 : Outline.activeIndex(heads.map(h => h.getBoundingClientRect().top), 80);
  const shown = Outline.visible(entries, active);
  links.forEach((a, i) => { a.classList.toggle('active', i === active); a.hidden = !shown[i]; });
  const a = links[active];
  if (!a) return;
  if (a.offsetTop < toc.scrollTop + 40) toc.scrollTop = a.offsetTop - 40;
  else if (a.offsetTop + a.offsetHeight > toc.scrollTop + toc.clientHeight) toc.scrollTop = a.offsetTop + a.offsetHeight - toc.clientHeight + 8;
}
function queueToc() { if (!tocQueued) { tocQueued = true; requestAnimationFrame(updateToc); } }
function setOutline(on) {
  root.dataset.outline = on ? 'on' : 'off';
  window.webkit?.messageHandlers?.outline?.postMessage(on);
  queueToc();
}
addEventListener('scroll', queueToc, { passive: true });
addEventListener('resize', queueToc);
toc.addEventListener('click', e => {
  const a = e.target.closest('a');
  if (a) { e.preventDefault(); heads[+a.dataset.i].scrollIntoView({ behavior: 'smooth', block: 'start' }); }
  else if (e.target.closest('#tochide')) setOutline(false);
});
tocShow.addEventListener('click', () => setOutline(true));
function decorateCode() {
  document.querySelectorAll('#c pre:not(.error)').forEach(pre => {
    const code = pre.querySelector('code');
    const box = document.createElement('div'), head = document.createElement('div');
    const label = document.createElement('span'), copy = document.createElement('button');
    box.className = 'codeblock';
    head.className = 'code-head';
    label.textContent = ((code && code.className.match(/language-(\S+)/)) || [])[1] || '';
    copy.className = 'code-copy';
    copy.title = 'Copy code';
    copy.textContent = 'Copy';
    head.append(label, copy);
    pre.replaceWith(box);
    box.append(head, pre);
  });
}
document.addEventListener('click', e => {
  const b = e.target.closest('.code-copy');
  if (!b) return;
  const text = b.closest('.codeblock').querySelector('pre').textContent;
  const handler = window.webkit?.messageHandlers?.copyText;
  if (handler) handler.postMessage(text); else navigator.clipboard?.writeText(text);
  b.textContent = 'Copied ✓';
  b.classList.add('done');
  clearTimeout(b.resetTimer);
  b.resetTimer = setTimeout(() => { b.textContent = 'Copy'; b.classList.remove('done'); }, 1500);
});
function decorateBlocks() {
  document.querySelectorAll('#c blockquote').forEach(q => {
    const p = q.firstElementChild, node = p && p.tagName === 'P' && p.firstChild;
    const found = node && node.nodeType === Node.TEXT_NODE && Blocks.alert(node.nodeValue);
    if (!found) return;
    node.nodeValue = found.rest;
    if (!p.textContent.trim() && !p.querySelector('img, code')) p.remove();
    const title = document.createElement('div');
    title.className = 'callout-title';
    title.textContent = found.type[0].toUpperCase() + found.type.slice(1);
    q.classList.add('callout', 'callout-' + found.type);
    q.prepend(title);
  });
}
