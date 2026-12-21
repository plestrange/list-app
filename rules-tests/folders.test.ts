import { assertFails, assertSucceeds, type RulesTestEnvironment } from '@firebase/rules-unit-testing';
import { collection, deleteDoc, doc, getDoc, getDocs, query, serverTimestamp, setDoc, updateDoc, where } from 'firebase/firestore';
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

const folder = (ownerUid: string) => ({
  ownerUid,
  name: 'Woodworking',
  position: 1024,
  sortMode: 'manual',
  createdAt: serverTimestamp(),
  updatedAt: serverTimestamp(),
});

test('an owner creates, reads, updates and deletes their folder', async () => {
  const db = env.authenticatedContext('alice').firestore();
  await assertSucceeds(setDoc(doc(db, 'folders/f1'), folder('alice')));
  await assertSucceeds(getDoc(doc(db, 'folders/f1')));
  await assertSucceeds(updateDoc(doc(db, 'folders/f1'), { name: 'Shop', updatedAt: serverTimestamp() }));
  await assertSucceeds(updateDoc(doc(db, 'folders/f1'), { sortMode: 'title', position: 2048 }));
  await assertSucceeds(deleteDoc(doc(db, 'folders/f1')));
});

test('a folder cannot be created for someone else', async () => {
  const db = env.authenticatedContext('alice').firestore();
  await assertFails(setDoc(doc(db, 'folders/f1'), folder('bob')));
});

test('another member cannot read, change or delete the folder', async () => {
  await seed(env, 'folders/f1', { ...folder('alice'), createdAt: new Date(), updatedAt: new Date() });
  const db = env.authenticatedContext('bob').firestore();
  await assertFails(getDoc(doc(db, 'folders/f1')));
  await assertFails(updateDoc(doc(db, 'folders/f1'), { name: 'Mine now' }));
  await assertFails(deleteDoc(doc(db, 'folders/f1')));
});

test('ownerUid cannot change', async () => {
  await seed(env, 'folders/f1', { ...folder('alice'), createdAt: new Date(), updatedAt: new Date() });
  const db = env.authenticatedContext('alice').firestore();
  await assertFails(updateDoc(doc(db, 'folders/f1'), { ownerUid: 'bob' }));
});

test('a folder takes no unknown fields and a valid sortMode only', async () => {
  const db = env.authenticatedContext('alice').firestore();
  await assertFails(setDoc(doc(db, 'folders/f1'), { ...folder('alice'), colour: 'red' }));
  await assertFails(setDoc(doc(db, 'folders/f1'), { ...folder('alice'), sortMode: 'random' }));
});

test('a non-member cannot use folders', async () => {
  const db = env.authenticatedContext('stranger').firestore();
  await assertFails(setDoc(doc(db, 'folders/f1'), folder('stranger')));
  await seed(env, 'folders/f2', { ...folder('stranger'), createdAt: new Date(), updatedAt: new Date() });
  await assertFails(getDoc(doc(db, 'folders/f2')));
});

test('a query on your own folders succeeds; a query over all folders is refused', async () => {
  await seed(env, 'folders/f1', { ...folder('alice'), createdAt: new Date(), updatedAt: new Date() });
  await seed(env, 'folders/f2', { ...folder('bob'), createdAt: new Date(), updatedAt: new Date() });
  const db = env.authenticatedContext('alice').firestore();
  await assertSucceeds(getDocs(query(collection(db, 'folders'), where('ownerUid', '==', 'alice'))));
  await assertFails(getDocs(collection(db, 'folders')));
});
