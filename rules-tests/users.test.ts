import { assertFails, assertSucceeds, type RulesTestEnvironment } from '@firebase/rules-unit-testing';
import { doc, getDoc, serverTimestamp, setDoc, updateDoc } from 'firebase/firestore';
import { afterAll, beforeAll, beforeEach, test } from 'vitest';

import { addMember, seed, setup } from './helpers';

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

const newUser = () => ({
  name: 'Alice',
  email: 'a@example.com',
  createdAt: serverTimestamp(),
  updatedAt: serverTimestamp(),
});

test('a member creates their own user document and reads it', async () => {
  const db = env.authenticatedContext('alice').firestore();
  await assertSucceeds(setDoc(doc(db, 'users/alice'), newUser()));
  await assertSucceeds(getDoc(doc(db, 'users/alice')));
});

test('a member updates name, email and views; createdAt stays', async () => {
  await seed(env, 'users/alice', { name: 'A', email: 'a@x', createdAt: new Date(), updatedAt: new Date() });
  const db = env.authenticatedContext('alice').firestore();
  await assertSucceeds(updateDoc(doc(db, 'users/alice'), { name: 'Al', email: 'al@x', updatedAt: serverTimestamp() }));
  await assertSucceeds(updateDoc(doc(db, 'users/alice'), { 'views.unfiled.sort': 'title', updatedAt: serverTimestamp() }));
  await assertFails(updateDoc(doc(db, 'users/alice'), { createdAt: serverTimestamp() }));
});

test('a user document takes no other fields', async () => {
  const db = env.authenticatedContext('alice').firestore();
  await assertFails(setDoc(doc(db, 'users/alice'), { ...newUser(), admin: true }));
});

test('a member cannot touch or read another user\'s document', async () => {
  await seed(env, 'users/bob', { name: 'B', email: 'b@x', createdAt: new Date(), updatedAt: new Date() });
  const db = env.authenticatedContext('alice').firestore();
  await assertFails(setDoc(doc(db, 'users/bob'), newUser()));
  await assertFails(updateDoc(doc(db, 'users/bob'), { name: 'Hacked' }));
  await assertFails(getDoc(doc(db, 'users/bob')));
});

test('a non-member cannot create their user document', async () => {
  const db = env.authenticatedContext('stranger').firestore();
  await assertFails(setDoc(doc(db, 'users/stranger'), newUser()));
});
