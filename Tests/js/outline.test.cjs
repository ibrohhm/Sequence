const test = require('node:test');
const assert = require('node:assert/strict');
const O = require('../../App/Resources/outline.js');

test('slug lowercases and dashes', () => assert.equal(O.slug('Section 3: Modal Repayment (Agent)'), 'section-3-modal-repayment-agent'));
test('slug keeps non-latin letters', () => assert.equal(O.slug('Langkah Ü 1'), 'langkah-ü-1'));
test('slug of symbols is section', () => assert.equal(O.slug('!!! 🚀'), 'section'));

// Runbooks repeat "Step 1" in every section; each click must land in its own section.
test('build makes duplicate ids unique', () => assert.deepEqual(
  O.build([{ level: 2, text: 'A' }, { level: 3, text: 'Step 1' }, { level: 2, text: 'B' }, { level: 3, text: 'Step 1' }, { level: 3, text: '!!!' }, { level: 3, text: '?' }]).map(e => e.id),
  ['h-a', 'h-step-1', 'h-b', 'h-step-1-2', 'h-section', 'h-section-2']));

test('activeIndex is last heading at or above offset', () => assert.equal(O.activeIndex([-300, -10, 80, 400], 80), 2));
test('activeIndex is -1 above first heading', () => assert.equal(O.activeIndex([120, 400], 80), -1));

// h3s show only under the section being read, so long runbooks keep a short outline.
const doc = [{ level: 1 }, { level: 2 }, { level: 3 }, { level: 3 }, { level: 2 }, { level: 3 }];
test('h3 shows only under active h2', () => assert.deepEqual(O.visible(doc, 4), [true, true, false, false, true, true]));
test('active h3 keeps its siblings', () => assert.deepEqual(O.visible(doc, 3), [true, true, true, true, true, false]));
test('no active hides all h3', () => assert.deepEqual(O.visible(doc, -1), [true, true, false, false, true, false]));
test('h3 before any h1/h2 always shows', () => assert.deepEqual(O.visible([{ level: 3 }, { level: 2 }, { level: 3 }], -1), [true, true, false]));

// "## TOC" is common in markdown; its id must not take over the page's own #toc, #ov, #c elements.
test('build ids never clash with page element ids', () => {
  const ids = O.build(['TOC', 'Toc hide', 'Ov', 'Ovx', 'C', 'Toc show'].map(text => ({ level: 2, text }))).map(e => e.id);
  for (const own of ['toc', 'tochide', 'tocshow', 'ov', 'ovx', 'ovb', 'c']) assert.ok(!ids.includes(own), own);
});
