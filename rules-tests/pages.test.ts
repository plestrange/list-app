import { assertFails, assertSucceeds, type RulesTestEnvironment } from '@firebase/rules-unit-testing';
import { collection, deleteDoc, deleteField, doc, getDoc, getDocs, query, serverTimestamp, setDoc, updateDoc, where } from 'firebase/firestore';
import { afterAll, beforeAll, beforeEach, expect, test } from 'vitest';

import { addMember, daysAgo, seed, setup } from './helpers';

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

/** A valid new note, as the app's createNote writes it. */
const note = (uid: string, over: Record<string, unknown> = {}) => ({
  kind: 'note',
  title: 'Shopping ideas',
  ownerUid: uid,
  body: '',
  saveId: 's0',
  baseSaveId: 's0',
  lastSaveBy: { [uid]: 's0' },
  folderPos: {},
  newFor: [],
  sharedWith: [],
  createdAt: serverTimestamp(),
  updatedAt: serverTimestamp(),
  ...over,
});

/** A valid new shopping list, as the app's createList writes its page. */
const shopping = (uid: string, over: Record<string, unknown> = {}) => ({
  kind: 'shopping',
  title: 'Grocery',
  ownerUid: uid,
  defaultAisleOrder: [],
  folderPos: { [uid]: { folderId: null, position: 1024 } },
  newFor: [],
  sharedWith: [],
  createdAt: serverTimestamp(),
  updatedAt: serverTimestamp(),
  ...over,
});

/** The same list as it sits in the database. */
const storedShopping = (uid: string, over: Record<string, unknown> = {}) =>
  shopping(uid, { createdAt: new Date(), updatedAt: new Date(), ...over });

/** The same note as it sits in the database, for tests that change it. */
const stored = (uid: string, over: Record<string, unknown> = {}) =>
  note(uid, { createdAt: new Date(), updatedAt: new Date(), ...over });

const alice = () => env.authenticatedContext('alice').firestore();
const bob = () => env.authenticatedContext('bob').firestore();

/** A body save as the app writes it. */
const save = (uid: string, body: string, base: string, id: string) => ({
  body,
  baseSaveId: base,
  saveId: id,
  [`lastSaveBy.${uid}`]: id,
  updatedAt: serverTimestamp(),
});

test('a member can create and read their own note', async () => {
  await assertSucceeds(setDoc(doc(alice(), 'pages/p1'), note('alice')));
  await assertSucceeds(getDoc(doc(alice(), 'pages/p1')));
});

test('a non-member cannot read a page they own', async () => {
  await seed(env, 'pages/p1', stored('stranger'));
  const db = env.authenticatedContext('stranger').firestore();
  await assertFails(getDoc(doc(db, 'pages/p1')));
  await assertFails(setDoc(doc(db, 'pages/p2'), note('stranger')));
});

test('a member cannot read another person\'s page', async () => {
  await seed(env, 'pages/p1', stored('alice'));
  await assertFails(getDoc(doc(bob(), 'pages/p1')));
});

test('a note starts private, new for no one, with a saveId and lastSaveBy {me: saveId}', async () => {
  const db = alice();
  await assertFails(setDoc(doc(db, 'pages/a'), note('alice', { sharedWith: ['bob'] })));
  await assertFails(setDoc(doc(db, 'pages/b'), note('alice', { newFor: ['bob'] })));
  const noSaveId: Record<string, unknown> = note('alice');
  delete noSaveId.saveId;
  await assertFails(setDoc(doc(db, 'pages/c'), noSaveId));
  await assertFails(setDoc(doc(db, 'pages/d'), note('alice', { lastSaveBy: {} })));
  await assertFails(setDoc(doc(db, 'pages/e'), note('alice', { lastSaveBy: { bob: 's0' } })));
  await assertFails(setDoc(doc(db, 'pages/f'), note('alice', { baseSaveId: 'other' })));
  await assertFails(setDoc(doc(db, 'pages/g'), note('alice', { ownerUid: 'bob' })));
  await assertFails(setDoc(doc(db, 'pages/h'), note('alice', { kind: 'shopping' })));
  await assertFails(setDoc(doc(db, 'pages/i'), note('alice', { deletedAt: serverTimestamp() })));
});

test('a page created with folderPos {}, newFor [] and sharedWith [] can be filed later', async () => {
  const db = alice();
  await assertSucceeds(setDoc(doc(db, 'pages/p1'), note('alice')));
  await assertSucceeds(updateDoc(doc(db, 'pages/p1'), { 'folderPos.alice': { folderId: 'f1', position: 1024 } }));
  await assertSucceeds(updateDoc(doc(db, 'pages/p1'), { 'folderPos.alice': { folderId: null, position: 2048 } }));
  for (const missing of ['folderPos', 'newFor', 'sharedWith', 'body', 'title']) {
    const data: Record<string, unknown> = note('alice');
    delete data[missing];
    await assertFails(setDoc(doc(db, `pages/no-${missing}`), data));
  }
});

test('a body save must start from the stored saveId and record lastSaveBy', async () => {
  await seed(env, 'pages/p1', stored('alice'));
  const ref = doc(alice(), 'pages/p1');
  await assertSucceeds(updateDoc(ref, save('alice', 'hello', 's0', 's1')));
  // base is not the stored saveId
  await assertFails(updateDoc(ref, save('alice', 'x', 's0', 's2')));
  // saveId unchanged
  await assertFails(updateDoc(ref, save('alice', 'x', 's1', 's1')));
  // lastSaveBy not recorded
  await assertFails(updateDoc(ref, { body: 'x', baseSaveId: 's1', saveId: 's2', updatedAt: serverTimestamp() }));
  // lastSaveBy records some other id
  await assertFails(updateDoc(ref, { ...save('alice', 'x', 's1', 's2'), 'lastSaveBy.alice': 'zzz' }));
  // lastSaveBy for someone else changed
  await assertFails(updateDoc(ref, { ...save('alice', 'x', 's1', 's2'), 'lastSaveBy.bob': 's2' }));
  // changing only saveId is not a save
  await assertFails(updateDoc(ref, { saveId: 's9', [`lastSaveBy.alice`]: 's9' }));
  await assertSucceeds(updateDoc(ref, save('alice', 'again', 's1', 's2')));
});

test('the second of two queued saves is refused after another save landed', async () => {
  await seed(env, 'pages/p1', stored('alice'));
  const ref = doc(alice(), 'pages/p1');
  // B's save s0 -> b1 lands first (the same owner standing in for the other phone)
  await assertSucceeds(updateDoc(ref, save('alice', 'B', 's0', 'b1')));
  // A's queued s0 -> a1 is refused, and so is a1 -> a2
  await assertFails(updateDoc(ref, save('alice', 'A', 's0', 'a1')));
  await assertFails(updateDoc(ref, save('alice', 'A2', 'a1', 'a2')));
});

test('a title-only change needs no saveId', async () => {
  await seed(env, 'pages/p1', stored('alice'));
  await assertSucceeds(updateDoc(doc(alice(), 'pages/p1'), { title: 'New title', updatedAt: serverTimestamp() }));
});

test('lastSaveBy cannot change without a save', async () => {
  await seed(env, 'pages/p1', stored('alice'));
  await assertFails(updateDoc(doc(alice(), 'pages/p1'), { 'lastSaveBy.alice': 'forged' }));
});

test('a stale save with the same body and a new saveId is refused', async () => {
  await seed(env, 'pages/p1', stored('alice', { body: 'same', saveId: 's5', baseSaveId: 's5', lastSaveBy: { alice: 's5' } }));
  await assertFails(updateDoc(doc(alice(), 'pages/p1'), save('alice', 'same', 's0', 's6')));
});

test('ownerUid and kind never change', async () => {
  await seed(env, 'pages/p1', stored('alice'));
  const ref = doc(alice(), 'pages/p1');
  await assertFails(updateDoc(ref, { ownerUid: 'bob' }));
  await assertFails(updateDoc(ref, { kind: 'shopping' }));
});

test('unknown fields are refused', async () => {
  await assertFails(setDoc(doc(alice(), 'pages/p1'), note('alice', { colour: 'red' })));
  await seed(env, 'pages/p2', stored('alice'));
  await assertFails(updateDoc(doc(alice(), 'pages/p2'), { colour: 'red' }));
});

test('a query on your own pages succeeds; a query over all pages is refused', async () => {
  await seed(env, 'pages/p1', stored('alice'));
  await seed(env, 'pages/p2', stored('bob'));
  await assertSucceeds(getDocs(query(collection(alice(), 'pages'), where('ownerUid', '==', 'alice'))));
  await assertFails(getDocs(collection(alice(), 'pages')));
  await assertFails(getDocs(query(collection(alice(), 'pages'), where('ownerUid', '==', 'bob'))));
});

test('a page can be deleted only by its owner, only while in Trash', async () => {
  await seed(env, 'pages/live', stored('alice'));
  await seed(env, 'pages/trashed', stored('alice', { deletedAt: daysAgo(31) }));
  await seed(env, 'pages/bobs', stored('bob', { deletedAt: daysAgo(31) }));
  await assertFails(deleteDoc(doc(alice(), 'pages/live')));
  await assertFails(deleteDoc(doc(alice(), 'pages/bobs')));
  await assertSucceeds(deleteDoc(doc(alice(), 'pages/trashed')));
});

test('a page is deleted for good only 30 days after it went to Trash', async () => {
  await seed(env, 'pages/recent', stored('alice', { deletedAt: daysAgo(29) }));
  await seed(env, 'pages/old', stored('alice', { deletedAt: daysAgo(31) }));
  await assertFails(deleteDoc(doc(alice(), 'pages/recent')));
  await assertSucceeds(deleteDoc(doc(alice(), 'pages/old')));
});

test("deletedAt is the server's time", async () => {
  await seed(env, 'pages/p1', stored('alice'));
  const ref = doc(alice(), 'pages/p1');
  await assertFails(updateDoc(ref, { deletedAt: daysAgo(31) }));
  await assertSucceeds(updateDoc(ref, { deletedAt: serverTimestamp() }));
  await assertFails(updateDoc(ref, { deletedAt: daysAgo(31) }));
  // An edit that leaves it alone, such as one queued offline, still lands.
  await assertSucceeds(updateDoc(ref, { title: 'Edited in Trash', updatedAt: serverTimestamp() }));
  await assertSucceeds(updateDoc(ref, { deletedAt: deleteField() }));
});

test('only the owner sets or clears deletedAt', async () => {
  await seed(env, 'pages/p1', stored('alice'));
  await assertFails(updateDoc(doc(bob(), 'pages/p1'), { deletedAt: serverTimestamp() }));
  const ref = doc(alice(), 'pages/p1');
  await assertSucceeds(updateDoc(ref, { deletedAt: serverTimestamp() }));
  await assertFails(updateDoc(doc(bob(), 'pages/p1'), { deletedAt: deleteField() }));
  await assertSucceeds(updateDoc(ref, { deletedAt: deleteField() }));
});

test('a body is saved only into a note', async () => {
  await seed(env, 'pages/p1', storedShopping('alice'));
  await assertFails(updateDoc(doc(alice(), 'pages/p1'), save('alice', 'x', 's0', 's1')));
  await assertSucceeds(updateDoc(doc(alice(), 'pages/p1'), { title: 'still editable', updatedAt: serverTimestamp() }));
});

test('a member can create, title, file, trash and restore a shopping list', async () => {
  const ref = doc(alice(), 'pages/p1');
  await assertSucceeds(setDoc(ref, shopping('alice')));
  await assertSucceeds(getDoc(ref));
  await assertSucceeds(updateDoc(ref, { title: 'Hardware', updatedAt: serverTimestamp() }));
  await assertSucceeds(updateDoc(ref, { 'folderPos.alice': { folderId: 'f1', position: 2048 } }));
  await assertSucceeds(updateDoc(ref, { defaultAisleOrder: ['a1'], updatedAt: serverTimestamp() }));
  await assertSucceeds(updateDoc(ref, { deletedAt: serverTimestamp() }));
  await assertSucceeds(updateDoc(ref, { deletedAt: deleteField() }));
});

test('a shopping list has no note fields, and a note no shopping fields', async () => {
  const db = alice();
  await assertFails(setDoc(doc(db, 'pages/a'), shopping('alice', { body: '' })));
  const noOrder: Record<string, unknown> = shopping('alice');
  delete noOrder.defaultAisleOrder;
  await assertFails(setDoc(doc(db, 'pages/b'), noOrder));
  await assertFails(setDoc(doc(db, 'pages/c'), shopping('alice', { defaultAisleOrder: 'x' })));
  await assertFails(setDoc(doc(db, 'pages/d'), note('alice', { defaultAisleOrder: [] })));
});

test("a store's aisle order is set by its own path, and leaves the others", async () => {
  await seed(env, 'pages/p1', storedShopping('alice'));
  const ref = doc(alice(), 'pages/p1');
  await assertSucceeds(updateDoc(ref, { 'storeAisleOrders.s1': ['a1'], updatedAt: serverTimestamp() }));
  await assertSucceeds(updateDoc(ref, { 'storeAisleOrders.s2': ['a1'], updatedAt: serverTimestamp() }));
  expect((await getDoc(ref)).data()?.storeAisleOrders).toEqual({ s1: ['a1'], s2: ['a1'] });
});

test("a store's aisle order can be removed, leaving the others", async () => {
  await seed(env, 'pages/p1', storedShopping('alice'));
  const ref = doc(alice(), 'pages/p1');
  const orders = { 'storeAisleOrders.s1': ['a1'], 'storeAisleOrders.s2': ['a1'] };
  await assertSucceeds(updateDoc(ref, { ...orders, updatedAt: serverTimestamp() }));
  await assertSucceeds(updateDoc(ref, { 'storeAisleOrders.s1': deleteField(), updatedAt: serverTimestamp() }));
  expect((await getDoc(ref)).data()?.storeAisleOrders).toEqual({ s2: ['a1'] });
});

test('storeAisleOrders is a map, on shopping lists only', async () => {
  const db = alice();
  await assertFails(setDoc(doc(db, 'pages/a'), shopping('alice', { storeAisleOrders: ['a1'] })));
  await assertFails(setDoc(doc(db, 'pages/b'), note('alice', { storeAisleOrders: {} })));
  await assertSucceeds(setDoc(doc(db, 'pages/c'), shopping('alice', { storeAisleOrders: {} })));
});

test('a shopping list starts private and not in Trash', async () => {
  const db = alice();
  await assertFails(setDoc(doc(db, 'pages/a'), shopping('alice', { sharedWith: ['bob'] })));
  await assertFails(setDoc(doc(db, 'pages/b'), shopping('alice', { newFor: ['bob'] })));
  await assertFails(setDoc(doc(db, 'pages/c'), shopping('bob')));
  await assertFails(setDoc(doc(db, 'pages/d'), shopping('alice', { deletedAt: serverTimestamp() })));
});

test('only the owner reads or changes a shopping list', async () => {
  await seed(env, 'pages/p1', storedShopping('alice'));
  await assertFails(getDoc(doc(bob(), 'pages/p1')));
  await assertFails(updateDoc(doc(bob(), 'pages/p1'), { title: 'x', updatedAt: serverTimestamp() }));
});

test('kinds this version does not know are refused', async () => {
  for (const kind of ['recipe', 'pantry']) {
    await assertFails(setDoc(doc(alice(), `pages/n-${kind}`), note('alice', { kind })));
    await assertFails(setDoc(doc(alice(), `pages/s-${kind}`), shopping('alice', { kind })));
  }
});
