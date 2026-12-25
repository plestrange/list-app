import { assertFails, assertSucceeds, type RulesTestEnvironment } from '@firebase/rules-unit-testing';
import {
  arrayRemove,
  arrayUnion,
  collection,
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  serverTimestamp,
  setDoc,
  updateDoc,
} from 'firebase/firestore';
import { afterAll, beforeAll, beforeEach, expect, test } from 'vitest';

import { addMember, seed, setup } from './helpers';

let env: RulesTestEnvironment;

beforeAll(async () => {
  env = await setup();
});
beforeEach(async () => {
  await env.clearFirestore();
  // Alice and Bob are in home, Carol in another household, Dave in none. The
  // stranger isn't a member at all.
  await addMember(env, 'alice');
  await addMember(env, 'bob');
  await seed(env, 'members/carol', { name: 'carol', householdId: 'cabin' });
  await seed(env, 'members/dave', { name: 'dave' });
});
afterAll(async () => {
  await env.cleanup();
});

type Data = Record<string, unknown>;

const outsiders = ['carol', 'dave', 'stranger'];
const db = (uid: string) => env.authenticatedContext(uid).firestore();
const home = (uid: string) => doc(db(uid), 'households/home');
const store = (uid: string, id = 's1') => doc(db(uid), `households/home/stores/${id}`);
const stores = (uid: string) => collection(db(uid), 'households/home/stores');

/** The join, exactly as the app sends it on every sign-in. */
const join = (uid: string, hid = 'home') =>
  setDoc(
    doc(db(uid), `households/${hid}`),
    { memberUids: arrayUnion(uid), updatedAt: serverTimestamp() },
    { merge: true },
  );

/** A valid new store, as the app's createStore writes it. */
const newStore = (over: Data = {}): Data => ({
  name: 'Costco',
  position: 1024,
  createdAt: serverTimestamp(),
  updatedAt: serverTimestamp(),
  ...over,
});
const seedHome = () => seed(env, 'households/home', { memberUids: ['alice', 'bob'], updatedAt: new Date() });

test('the first to sign in creates the household, the other joins, and both may repeat it', async () => {
  for (const uid of ['alice', 'alice', 'bob', 'bob', 'alice']) await assertSucceeds(join(uid));
  expect((await assertSucceeds(getDoc(home('bob')))).data()?.memberUids).toEqual(['alice', 'bob']);
});

test('only someone whose members document names the household may join or read it', async () => {
  for (const uid of outsiders) await assertFails(join(uid));
  await seedHome();
  for (const uid of outsiders) {
    await assertFails(join(uid));
    await assertFails(getDoc(home(uid)));
  }
});

test('no one removes a member, adds someone else, or lists one twice', async () => {
  await seedHome();
  for (const memberUids of [
    arrayRemove('bob'),
    arrayRemove('alice'),
    arrayUnion('carol'),
    ['alice', 'bob', 'bob'],
    'alice',
  ]) {
    await assertFails(updateDoc(home('alice'), { memberUids, updatedAt: serverTimestamp() }));
  }
});

test('a household starts with its creator only, and has no other fields', async () => {
  const valid = { memberUids: ['alice'], updatedAt: serverTimestamp() };
  await assertFails(setDoc(home('alice'), { ...valid, memberUids: ['alice', 'bob'] }));
  await assertFails(setDoc(home('alice'), { ...valid, memberUids: ['bob'] }));
  await assertFails(setDoc(home('alice'), { ...valid, name: 'Home' }));
  await assertFails(setDoc(home('alice'), { memberUids: ['alice'] }));
  await assertSucceeds(setDoc(home('alice'), valid));
  await assertFails(updateDoc(home('alice'), { name: 'Home', updatedAt: serverTimestamp() }));
});

test("a household can't be listed or deleted", async () => {
  await seedHome();
  await assertFails(getDocs(collection(db('alice'), 'households')));
  await assertFails(deleteDoc(home('alice')));
});

test("both people read and write the stores; others can't", async () => {
  await seedHome();
  await assertSucceeds(setDoc(store('alice'), newStore()));
  for (const uid of outsiders) {
    await assertFails(getDoc(store(uid)));
    await assertFails(getDocs(stores(uid)));
    await assertFails(setDoc(store(uid, 's2'), newStore()));
    await assertFails(updateDoc(store(uid), { name: 'X', updatedAt: serverTimestamp() }));
    await assertFails(updateDoc(store(uid), { position: 1, updatedAt: serverTimestamp() }));
    await assertFails(deleteDoc(store(uid)));
  }
  await assertSucceeds(getDoc(store('bob')));
  expect((await assertSucceeds(getDocs(stores('bob')))).size).toBe(1);
  await assertSucceeds(updateDoc(store('bob'), { name: 'Aldi', updatedAt: serverTimestamp() }));
  await assertSucceeds(updateDoc(store('bob'), { position: 512, updatedAt: serverTimestamp() }));
  await assertSucceeds(deleteDoc(store('bob')));
});

test('stores work before the join has landed', async () => {
  await assertSucceeds(setDoc(store('alice'), newStore()));
  await assertSucceeds(getDocs(stores('alice')));
});

test('a store has exactly its fields, and createdAt never changes', async () => {
  for (const key of Object.keys(newStore())) {
    const missing = newStore();
    delete missing[key];
    await assertFails(setDoc(store('alice'), missing));
  }
  for (const bad of [{ name: 7 }, { position: '1' }, { searchUrl: 'x' }]) {
    await assertFails(setDoc(store('alice'), newStore(bad)));
  }
  await assertSucceeds(setDoc(store('alice'), newStore()));
  await assertFails(updateDoc(store('alice'), { createdAt: new Date(0), updatedAt: serverTimestamp() }));
  await assertFails(updateDoc(store('alice'), { searchUrl: 'x', updatedAt: serverTimestamp() }));
});

test('a deleted store can be made again under its ID', async () => {
  await assertSucceeds(setDoc(store('alice'), newStore()));
  await assertSucceeds(deleteDoc(store('alice')));
  await assertSucceeds(setDoc(store('alice'), newStore({ createdAt: new Date(0) })));
});
