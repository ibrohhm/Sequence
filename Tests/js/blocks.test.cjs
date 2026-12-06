const test = require('node:test');
const assert = require('node:assert/strict');
const B = require('../../App/Resources/blocks.js');

// GitHub/GitLab alert syntax, so the same file renders as a callout there too.
test('alert reads note, tip, warning in any case', () => {
  assert.deepEqual(B.alert('[!NOTE]\nUsed across all sections.'), { type: 'note', rest: 'Used across all sections.' });
  assert.deepEqual(B.alert('[!tip] Fetch the token first'), { type: 'tip', rest: 'Fetch the token first' });
  assert.deepEqual(B.alert('  [!Warning]'), { type: 'warning', rest: '' });
});
test('alert ignores plain quotes and other types', () => {
  assert.equal(B.alert('Plain quote'), null);
  assert.equal(B.alert('[!CAUTION] x'), null);
  assert.equal(B.alert('see [!NOTE] later'), null);
});

