// Pattern helpers for docs-style blocks in the markdown preview.
const Blocks = {
  alert(text) {
    const m = /^\s*\[!(note|tip|warning)\][ \t]*\n?/i.exec(text);
    return m ? { type: m[1].toLowerCase(), rest: text.slice(m[0].length) } : null;
  },
};
if (typeof module === 'object') module.exports = Blocks;
