import { assertFails, assertSucceeds, type RulesTestEnvironment } from '@firebase/rules-unit-testing';
import { deleteDoc, doc, getDoc, setDoc, updateDoc } from 'firebase/firestore';
import { afterAll, beforeAll, beforeEach, test } from 'vitest';

import { addMember, setup } from './helpers';

let env: RulesTestEnvironment;

beforeAll(async () => {
  env = await setup();
});
beforeEach(async () => {
  await env.clearFirestore();
  await addMember(env, 'alice');
  await addMember(env, 'bob');
});
afterAll(async () => {
  await env.cleanup();
});

test('a member reads their own members document', async () => {
  const db = env.authenticatedContext('alice').firestore();
  await assertSucceeds(getDoc(doc(db, 'members/alice')));
});

test('a signed-in stranger can ask whether they are a member (and is told no)', async () => {
  const db = env.authenticatedContext('stranger').firestore();
  const snap = await assertSucceeds(getDoc(doc(db, 'members/stranger')));
  if (snap.exists()) throw new Error('stranger should have no members document');
});

test('a member cannot read anyone else\'s members document', async () => {
  const db = env.authenticatedContext('alice').firestore();
  await assertFails(getDoc(doc(db, 'members/bob')));
});

test('no one writes members/', async () => {
  const db = env.authenticatedContext('alice').firestore();
  await assertFails(setDoc(doc(db, 'members/alice'), { name: 'Changed' }));
  await assertFails(updateDoc(doc(db, 'members/alice'), { name: 'Changed' }));
  await assertFails(deleteDoc(doc(db, 'members/alice')));
  await assertFails(setDoc(doc(db, 'members/new'), { name: 'New' }));
});

test('a signed-out visitor cannot read members/', async () => {
  const db = env.unauthenticatedContext().firestore();
  await assertFails(getDoc(doc(db, 'members/alice')));
});
