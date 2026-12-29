import { assertFails, assertSucceeds, type RulesTestEnvironment } from '@firebase/rules-unit-testing';
import { collection, doc, getDoc, getDocs, serverTimestamp, setDoc, updateDoc } from 'firebase/firestore';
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

test('a member cannot write another user\'s document', async () => {
  await seed(env, 'users/bob', { name: 'B', email: 'b@x', createdAt: new Date(), updatedAt: new Date() });
  const db = env.authenticatedContext('alice').firestore();
  await assertFails(setDoc(doc(db, 'users/bob'), newUser()));
  await assertFails(updateDoc(doc(db, 'users/bob'), { name: 'Hacked' }));
});

test('a non-member cannot create their user document', async () => {
  const db = env.authenticatedContext('stranger').firestore();
  await assertFails(setDoc(doc(db, 'users/stranger'), newUser()));
});

/** Alice and Bob are in home, Carol in another household, Dave and Erin in none. */
async function seedPeople() {
  await seed(env, 'members/carol', { name: 'carol', householdId: 'cabin' });
  await seed(env, 'members/dave', { name: 'dave' });
  await seed(env, 'members/erin', { name: 'erin' });
  for (const uid of ['alice', 'bob', 'carol', 'dave', 'erin']) {
    await seed(env, `users/${uid}`, { name: uid, email: `${uid}@x`, createdAt: new Date(), updatedAt: new Date() });
  }
}
const read = (as: string, uid: string) =>
  getDoc(doc(env.authenticatedContext(as).firestore(), `users/${uid}`));

test('people in one household read each other\'s user document', async () => {
  await seedPeople();
  await assertSucceeds(read('alice', 'bob'));
  await assertSucceeds(read('bob', 'alice'));
});

test('no one else reads it', async () => {
  await seedPeople();
  await assertFails(read('alice', 'carol'));
  // Neither has a household, which is not the same as sharing one.
  await assertFails(read('dave', 'erin'));
  await assertFails(read('stranger', 'bob'));
  await assertFails(read('alice', 'nobody'));
  await assertFails(getDocs(collection(env.authenticatedContext('alice').firestore(), 'users')));
});
