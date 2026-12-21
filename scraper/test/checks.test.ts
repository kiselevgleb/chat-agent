import { test } from 'node:test';
import assert from 'node:assert/strict';
import { checkThresholds, findDuplicateKeys } from '../src/checks.js';
import type { Parsed } from '../src/types.js';

const min = { branches: 3, doctors: 15, services: 150, articles: 20 };

test('thresholds: the first run is checked against the minimums', () => {
  assert.deepEqual(checkThresholds({ branches: 3, doctors: 21, services: 229, articles: 60 }, min, null), []);
  assert.deepEqual(checkThresholds({ branches: 3, doctors: 0, services: 229, articles: 60 }, min, null),
                   ['doctors: 0 < 15']);
});

test('thresholds: under half of the last run is rejected, even above the minimum', () => {
  const prev = { branches: 3, doctors: 21, services: 400, articles: 60 };
  assert.deepEqual(checkThresholds({ branches: 3, doctors: 21, services: 180, articles: 60 }, min, prev),
                   ['services: 180 < 200']);
});

test('a duplicate service key within one branch is found', () => {
  const s = (branchKey: string, name: string) => ({ branchKey, name, category: '', price: 1,
    isFrom: false, priceText: '1 руб.', specialty: null });
  const parsed = { services: [s('a', 'Чистка'), s('a', ' чистка '), s('b', 'Чистка')] } as Parsed;
  assert.deepEqual(findDuplicateKeys(parsed), ['duplicate service: a|чистка']);
});
