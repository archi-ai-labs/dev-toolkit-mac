// The harness itself: settle() waits for a history pop however long jsdom takes to land it, so a
// whole-app test never asserts before the pop, and never leaves one to land in the next test.
import { expect, it } from 'vitest';
import { at, goBack, hashPath, settle } from './appHarness';

it('settle() waits for the pops in flight, even with no delay of its own', async () => {
  at('/a');
  window.history.pushState({}, '', '#/b');
  window.history.pushState({}, '', '#/c');
  await goBack(0);
  expect(hashPath()).toBe('/b');
  window.history.go(-1);
  await settle(0);
  expect(hashPath()).toBe('/a');
});

it('at() cancels a pop the test before left in flight', async () => {
  at('/a');
  window.history.pushState({}, '', '#/b');
  window.history.back();
  at('/c');
  await settle();
  expect(hashPath()).toBe('/c');
});
