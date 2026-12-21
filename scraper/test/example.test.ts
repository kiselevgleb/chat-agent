import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import example, { EXAMPLE_BASE } from '../sites/example.js';
import { countParsed, checkThresholds, findDuplicateKeys } from '../src/checks.js';
import type { Http } from '../src/types.js';

// Fake Http: serves fictional pages from fixtures, no network access
const files: Record<string, string> = {
  [`${EXAMPLE_BASE}/price/`]: 'price.html',
  [`${EXAMPLE_BASE}/specialists/`]: 'specialists.html',
};
const http: Http = {
  async get(url) {
    const file = files[url];
    if (!file) throw new Error(`no fixture for ${url}`);
    return readFile(new URL(`../fixtures/example/${file}`, import.meta.url), 'utf8');
  },
  async post() { throw new Error('the example does not use POST'); },
};

test('example: parses prices, doctors and FAQ', async () => {
  const p = await example.collect(http);

  assert.equal(p.services.length, 5);                       // a row without a price is skipped
  const parkCleaning = p.services.find(s => s.branchKey === 'park' && s.name === 'Профессиональная чистка');
  assert.equal(parkCleaning?.category, 'ГИГИЕНА ПОЛОСТИ РТА'); // category taken from the main branch
  assert.equal(parkCleaning?.specialty, 'Гигиена');
  assert.equal(p.services.find(s => s.name === 'Отбеливание')?.isFrom, true);
  // a table without a heading does not inherit the previous category
  const parkCaries = p.services.find(s => s.branchKey === 'park' && s.name === 'Лечение кариеса');
  assert.equal(parkCaries?.category, 'ТЕРАПИЯ');
  assert.equal(parkCaries?.specialty, 'Терапия');

  assert.equal(p.doctors.length, 2);                        // the administrator is not included
  const romashkina = p.doctors.find(d => d.key === '11');
  assert.deepEqual(romashkina?.specialties, ['Терапия', 'Гигиена']);
  assert.equal(romashkina?.bio, 'Опыт работы с 2015 года.');

  assert.equal(p.articles.length, 1);
  assert.equal(p.articles[0].title, 'Больно ли лечить зубы?');

  assert.deepEqual(findDuplicateKeys(p), []);
  assert.deepEqual(checkThresholds(countParsed(p), example.minimum, null), []);
});
