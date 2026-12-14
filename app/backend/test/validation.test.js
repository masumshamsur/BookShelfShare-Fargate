const test = require('node:test');
const assert = require('node:assert/strict');
const { validateBook, validateRequest, validateImageType, parseId } = require('../src/validation');

test('a complete book passes', () => {
  const { value, error } = validateBook({ title: ' Dune ', author: 'Frank Herbert', owner_name: 'Sam' });
  assert.equal(error, undefined);
  assert.equal(value.title, 'Dune');
  assert.equal(value.cover_key, null);
});

test('a book without a title is rejected', () => {
  assert.match(validateBook({ author: 'X', owner_name: 'Y' }).error, /title is required/);
});

test('cover_key must be one of our upload keys', () => {
  const base = { title: 'A', author: 'B', owner_name: 'C' };
  assert.ok(validateBook({ ...base, cover_key: '../../etc/passwd' }).error);
  const ok = validateBook({ ...base, cover_key: 'covers/123e4567-e89b-12d3-a456-426614174000.jpg' });
  assert.equal(ok.error, undefined);
});

test('borrow requests need a name and limit the message', () => {
  assert.ok(validateRequest({}).error);
  assert.ok(validateRequest({ borrower_name: 'Ana', message: 'x'.repeat(501) }).error);
  assert.equal(validateRequest({ borrower_name: 'Ana' }).error, undefined);
});

test('only images can be uploaded', () => {
  assert.equal(validateImageType('image/png').value, 'png');
  assert.ok(validateImageType('application/pdf').error);
});

test('ids must be positive integers', () => {
  assert.equal(parseId('7'), 7);
  assert.equal(parseId('0'), null);
  assert.equal(parseId('abc'), null);
});
