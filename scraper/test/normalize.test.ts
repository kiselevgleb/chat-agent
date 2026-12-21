import { test } from 'node:test';
import assert from 'node:assert/strict';
import { parsePrice, nameKey, chunkText, clean } from '../src/normalize.js';

test('parsePrice: price formats from the website', () => {
  assert.deepEqual(parsePrice('от 6 500 руб.'), { price: 6500, isFrom: true, priceText: 'от 6 500 руб.' });
  assert.deepEqual(parsePrice('от6 500 руб.'), { price: 6500, isFrom: true, priceText: 'от6 500 руб.' });
  assert.deepEqual(parsePrice('4 500 руб'), { price: 4500, isFrom: false, priceText: '4 500 руб' });
  assert.equal(parsePrice('1\u00a0800 руб.')?.price, 1800);
  assert.equal(parsePrice('700 руб.')?.price, 700);
  assert.equal(parsePrice(''), null);
  assert.equal(parsePrice('по запросу'), null);
});

test('nameKey: case, ё, quotes and spaces do not affect the key', () => {
  assert.equal(nameKey('  Анестезия «Проводниковая»  '), nameKey('анестезия проводниковая'));
  assert.equal(nameKey('Съёмный протез'), 'съемный протез');
});

test('clean: non-breaking and zero-width spaces', () => {
  assert.equal(clean('г. Примерск,\u00a0\u200bСеверная'), 'г. Примерск, Северная');
});

test('chunkText: joins paragraphs up to the limit', () => {
  const parts = chunkText(['a'.repeat(500), 'b'.repeat(500), 'c'.repeat(100)], 800);
  assert.equal(parts.length, 2);
  assert.equal(parts[1], `${'b'.repeat(500)}\n${'c'.repeat(100)}`);
});
