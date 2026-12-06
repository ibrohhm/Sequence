// Outline helpers for the markdown preview's table of contents panel.
const Outline = {
  slug(text) {
    return text.toLowerCase().replace(/[^\p{L}\p{N}]+/gu, '-').replace(/^-+|-+$/g, '') || 'section';
  },

  build(headings) {
    const used = new Set();
    return headings.map(({ level, text }) => {
      const base = 'h-' + Outline.slug(text);
      let id = base, n = 1;
      while (used.has(id)) id = base + '-' + ++n;
      used.add(id);
      return { level, text, id };
    });
  },

  activeIndex(tops, offset) {
    let active = -1;
    tops.forEach((top, i) => { if (top <= offset) active = i; });
    return active;
  },

  visible(entries, active) {
    let parent = -1;
    const parents = entries.map((e, i) => e.level < 3 ? (parent = i, i) : parent);
    const open = active < 0 ? -2 : parents[active];
    return entries.map((e, i) => e.level < 3 || parents[i] < 0 || parents[i] === open);
  },
};
if (typeof module === 'object') module.exports = Outline;
