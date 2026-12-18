import { assertFails, type RulesTestEnvironment } from '@firebase/rules-unit-testing';
import { doc, getDoc, setDoc } from 'firebase/firestore';
import { afterAll, beforeAll, beforeEach, test } from 'vitest';

import { setup } from './helpers';

let env: RulesTestEnvironment;

beforeAll(async () => {
  env = await setup();
});
beforeEach(async () => {
  await env.clearFirestore();
});
afterAll(async () => {
  await env.cleanup();
});

test('a signed-out visitor cannot read or write anything', async () => {
  const db = env.unauthenticatedContext().firestore();
  await assertFails(getDoc(doc(db, 'items/x')));
  await assertFails(setDoc(doc(db, 'items/x'), { a: 1 }));
});

test('a signed-in user cannot read or write anything yet', async () => {
  const db = env.authenticatedContext('alice').firestore();
  await assertFails(getDoc(doc(db, 'users/alice')));
  await assertFails(setDoc(doc(db, 'users/alice'), { a: 1 }));
});

test('no one can add themselves to the member allowlist', async () => {
  const db = env.authenticatedContext('stranger').firestore();
  await assertFails(setDoc(doc(db, 'members/stranger'), { name: 'Stranger' }));
});
