import { assertFails, assertSucceeds, type RulesTestEnvironment } from '@firebase/rules-unit-testing';
import {
  arrayRemove,
  arrayUnion,
  collection,
  deleteDoc,
  deleteField,
  doc,
  getDoc,
  getDocs,
  query,
  serverTimestamp,
  setDoc,
  updateDoc,
  where,
  writeBatch,
} from 'firebase/firestore';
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
  await seed(env, 'members/carol', { name: 'carol', householdId: 'cabin' });
  await seed(env, 'members/dave', { name: 'dave' });
  await seed(env, 'households/home', { memberUids: ['alice', 'bob'], updatedAt: new Date() });
  await seed(env, 'households/cabin', { memberUids: ['carol'], updatedAt: new Date() });
});
afterAll(async () => {
  await env.cleanup();
});

type Data = Record<string, unknown>;

const as = (uid: string) => env.authenticatedContext(uid).firestore();
const page = (uid: string, id = 'p') => doc(as(uid), `pages/${id}`);
const now = () => serverTimestamp();

/** A valid new note by [uid], as the app writes it. */
const note = (uid: string, over: Data = {}): Data => ({
  kind: 'note',
  title: 'Shopping ideas',
  ownerUid: uid,
  body: '',
  saveId: 's0',
  baseSaveId: 's0',
  lastSaveBy: { [uid]: 's0' },
  folderPos: { [uid]: { folderId: null, position: 1024 } },
  newFor: [],
  sharedWith: [],
  createdAt: now(),
  updatedAt: now(),
  ...over,
});
/** A valid new shopping list by [uid]. */
const list = (uid: string, over: Data = {}): Data => ({
  kind: 'shopping',
  title: 'Grocery',
  ownerUid: uid,
  defaultAisleOrder: [],
  folderPos: { [uid]: { folderId: null, position: 1024 } },
  newFor: [],
  sharedWith: [],
  createdAt: now(),
  updatedAt: now(),
  ...over,
});
const withBob: Data = { sharedWith: ['bob'], newFor: ['bob'] };
const aisle = (): Data => ({ name: 'Produce', createdAt: now(), updatedAt: now() });
const remembered = (): Data => ({ name: 'Milk', lastUsed: now() });
const entry = (addedBy: string, over: Data = {}): Data => ({
  name: 'Milk',
  aisleId: '',
  note: '',
  checked: false,
  position: 1024,
  addedBy,
  checkedBy: '',
  createdAt: now(),
  updatedAt: now(),
  ...over,
});

/** The app's writes: share (the owner), and unshare or leave (the same write). */
const share = (uid: string) => ({ sharedWith: arrayUnion(uid), newFor: arrayUnion(uid) });
const unshare = (uid: string) => ({ sharedWith: arrayRemove(uid), newFor: arrayRemove(uid) });
const opened = (uid: string) => ({ newFor: arrayRemove(uid) });
const title = (text: string) => ({ title: text, updatedAt: now() });
const save = (uid: string, base: string, id: string) => ({
  body: `by ${uid}`,
  baseSaveId: base,
  saveId: id,
  [`lastSaveBy.${uid}`]: id,
  updatedAt: now(),
});

/** What is stored at pages/p, whoever may read it. */
async function storedPage(): Promise<Data> {
  let data: Data | undefined;
  await env.withSecurityRulesDisabled(async (ctx) => {
    data = (await getDoc(doc(ctx.firestore(), 'pages/p'))).data();
  });
  return data!;
}

test('sharing lets the other person read, find and edit; unsharing stops it', async () => {
  await seed(env, 'pages/p', note('alice'));
  await assertFails(getDoc(page('bob')));
  await assertSucceeds(updateDoc(page('alice'), share('bob')));

  await assertSucceeds(getDoc(page('bob')));
  const shared = await assertSucceeds(
    getDocs(query(collection(as('bob'), 'pages'), where('sharedWith', 'array-contains', 'bob'))),
  );
  expect(shared.docs.map((d) => d.id)).toEqual(['p']);
  await assertSucceeds(updateDoc(page('bob'), title('Ideas')));
  await assertSucceeds(updateDoc(page('bob'), save('bob', 's0', 's1')));
  await assertSucceeds(updateDoc(page('alice'), save('alice', 's1', 's2')));

  await assertSucceeds(updateDoc(page('alice'), unshare('bob')));
  await assertFails(getDoc(page('bob')));
  await assertFails(updateDoc(page('bob'), title('Late')));
});

test('the shared query is only for yourself', async () => {
  await seed(env, 'pages/p', note('bob', { sharedWith: ['alice'] }));
  const pages = collection(as('bob'), 'pages');
  await assertFails(getDocs(query(pages, where('sharedWith', 'array-contains', 'alice'))));
});

test('someone who is not a member gets nothing from being on a page', async () => {
  await seed(env, 'pages/p', note('alice', { sharedWith: ['stranger'] }));
  await assertFails(getDoc(page('stranger')));
  await assertFails(updateDoc(page('stranger'), title('x')));
});

test('only people who joined my household can be shared with', async () => {
  await seed(env, 'pages/p', note('alice'));
  for (const uid of ['carol', 'dave', 'alice']) {
    await assertFails(updateDoc(page('alice'), share(uid)));
  }
  await assertFails(updateDoc(page('alice'), { sharedWith: ['bob', 'bob'] }));
  await seed(env, 'pages/d', note('dave'));
  await assertFails(updateDoc(page('dave', 'd'), share('bob')));
  await assertSucceeds(updateDoc(page('dave', 'd'), title('Mine')));
});

test('newFor names only people the page is shared with', async () => {
  await seed(env, 'pages/p', note('alice'));
  await assertFails(updateDoc(page('alice'), { newFor: arrayUnion('bob') }));
});

test('only the owner shares, trashes or deletes', async () => {
  // carol has joined too, so only bob not being the owner can refuse him.
  await seed(env, 'households/home', { memberUids: ['alice', 'bob', 'carol'], updatedAt: new Date() });
  await seed(env, 'pages/p', note('alice', withBob));
  await assertFails(updateDoc(page('bob'), share('carol')));
  await assertFails(updateDoc(page('bob'), { deletedAt: now() }));
  await seed(env, 'pages/old', note('alice', { ...withBob, deletedAt: daysAgo(31) }));
  await assertFails(updateDoc(page('bob', 'old'), { deletedAt: deleteField() }));
  await assertFails(deleteDoc(page('bob', 'old')));
  await assertSucceeds(updateDoc(page('alice'), share('carol')));
  await assertSucceeds(updateDoc(page('alice'), { deletedAt: now() }));
  await assertSucceeds(deleteDoc(page('alice', 'old')));
});

test("a person can leave, and can't come back by themselves", async () => {
  for (const newFor of [[], ['bob']]) {
    await seed(env, 'pages/p', note('alice', { sharedWith: ['bob'], newFor }));
    await assertFails(updateDoc(page('bob'), { ...unshare('bob'), ...title('Bye') }));
    if (newFor.length > 0) await assertFails(updateDoc(page('bob'), { sharedWith: arrayRemove('bob') }));
    await assertSucceeds(updateDoc(page('bob'), unshare('bob')));
    await assertFails(getDoc(page('bob')));
    await assertFails(updateDoc(page('bob'), share('bob')));
    await assertSucceeds(updateDoc(page('alice'), share('bob')));
  }
});

test("a person can't remove anyone else, or their badge", async () => {
  await seed(env, 'pages/p', note('alice', { sharedWith: ['bob', 'carol'], newFor: ['bob', 'carol'] }));
  await assertFails(updateDoc(page('bob'), unshare('carol')));
  await assertFails(updateDoc(page('bob'), { sharedWith: [], newFor: [] }));
  await assertFails(updateDoc(page('bob'), opened('carol')));
  await assertFails(updateDoc(page('bob'), { ownerUid: 'bob' }));
  await assertSucceeds(updateDoc(page('bob'), opened('bob')));
  await assertFails(updateDoc(page('bob'), { newFor: arrayUnion('bob') }));
  expect(await storedPage()).toMatchObject({ sharedWith: ['bob', 'carol'], newFor: ['carol'] });
});

test("leaving works while the page is in the owner's Trash", async () => {
  await seed(env, 'pages/p', note('alice', { ...withBob, deletedAt: daysAgo(2) }));
  // Queued before he saw it was in Trash.
  await assertSucceeds(updateDoc(page('bob'), save('bob', 's0', 's1')));
  await assertSucceeds(updateDoc(page('bob'), unshare('bob')));
});

test('each person files only their own copy', async () => {
  await seed(env, 'pages/p', note('alice', withBob));
  const at = (uid: string, position: number) => ({ [`folderPos.${uid}`]: { folderId: 'f', position } });
  await assertSucceeds(updateDoc(page('bob'), at('bob', 1)));
  await assertSucceeds(updateDoc(page('alice'), at('alice', 2)));
  await assertFails(updateDoc(page('bob'), at('alice', 3)));
  await assertFails(updateDoc(page('alice'), at('bob', 4)));
  await assertFails(updateDoc(page('alice'), { 'folderPos.bob': deleteField() }));
  await assertSucceeds(updateDoc(page('bob'), unshare('bob')));
  expect((await storedPage()).folderPos).toEqual({
    alice: { folderId: 'f', position: 2 },
    bob: { folderId: 'f', position: 1 },
  });
});

test('the owner still edits and unshares after the other person left the household', async () => {
  await seed(env, 'households/home', { memberUids: ['alice'], updatedAt: new Date() });
  await seed(env, 'pages/p', note('alice', withBob));
  await assertSucceeds(updateDoc(page('alice'), title('Still mine')));
  await assertSucceeds(updateDoc(page('alice'), save('alice', 's0', 's1')));
  await assertSucceeds(updateDoc(page('alice'), unshare('bob')));
  await assertFails(updateDoc(page('alice'), share('bob')));
});

test('a page can be created already shared', async () => {
  const withAlice = { sharedWith: ['alice'], newFor: ['alice'] };
  await assertSucceeds(setDoc(page('bob', 'ok'), note('bob', withAlice)));
  await assertFails(setDoc(page('bob', 'a'), note('bob', { sharedWith: ['carol'], newFor: ['carol'] })));
  await assertFails(setDoc(page('bob', 'b'), note('bob', withBob)));
  await assertFails(setDoc(page('bob', 'c'), note('bob', { newFor: ['alice'] })));
  const folderPos = {
    bob: { folderId: null, position: 1 },
    alice: { folderId: null, position: 1 },
  };
  await assertFails(setDoc(page('bob', 'd'), note('bob', { ...withAlice, folderPos })));
});

test('a list created shared, with 199 items, lands in one batch', async () => {
  const db = as('alice');
  const batch = writeBatch(db);
  batch.set(doc(db, 'pages/p'), list('alice', withBob));
  for (let i = 0; i < 199; i++) batch.set(doc(db, `pages/p/shoppingEntries/e${i}`), entry('alice'));
  await assertSucceeds(batch.commit());

  const children: [string, Data, Data][] = [
    ['aisles', aisle(), { name: 'Veg', updatedAt: now() }],
    ['rememberedItems', remembered(), { name: 'milk', lastUsed: now() }],
    ['shoppingEntries', entry('bob'), { note: '2 cans', updatedAt: now() }],
  ];
  for (const [name, valid, change] of children) {
    const path = `pages/p/${name}`;
    await assertSucceeds(getDocs(collection(as('bob'), path)));
    await assertSucceeds(setDoc(doc(as('bob'), `${path}/x`), valid));
    await assertSucceeds(updateDoc(doc(as('bob'), `${path}/x`), change));
    await assertSucceeds(deleteDoc(doc(as('bob'), `${path}/x`)));
  }
});

test('unsharing a list stops the other person reading and writing under it', async () => {
  await seed(env, 'pages/p', list('alice', withBob));
  await seed(env, 'pages/p/shoppingEntries/e', entry('bob'));
  const ref = doc(as('bob'), 'pages/p/shoppingEntries/e');
  await assertSucceeds(getDoc(ref));
  await assertSucceeds(updateDoc(page('alice'), unshare('bob')));
  await assertFails(getDoc(ref));
  await assertFails(updateDoc(ref, { note: 'late', updatedAt: now() }));
  await assertFails(deleteDoc(ref));
});

test('undoing a delete keeps who added the item', async () => {
  await seed(env, 'pages/p', list('alice', withBob));
  const at = (uid: string, id: string, list = 'p') => doc(as(uid), `pages/${list}/shoppingEntries/${id}`);
  await assertSucceeds(setDoc(at('bob', 'a'), entry('alice')));
  await assertSucceeds(setDoc(at('alice', 'b'), entry('bob')));
  await assertFails(setDoc(at('bob', 'c'), entry('carol')));
  await seed(env, 'pages/private', list('alice'));
  await assertFails(setDoc(at('alice', 'd', 'private'), entry('bob')));
});

test('each person undoes only their own checks', async () => {
  await seed(env, 'pages/p', list('alice', withBob));
  await seed(env, 'pages/p/shoppingEntries/e', entry('alice'));
  const at = (uid: string) => doc(as(uid), 'pages/p/shoppingEntries/e');
  const check = (uid: string) => ({ checked: true, checkedAt: now(), checkedBy: uid, updatedAt: now() });
  const undo = { checked: false, checkedAt: deleteField(), checkedBy: '', updatedAt: now() };
  await assertSucceeds(updateDoc(at('bob'), check('bob')));
  await assertFails(updateDoc(at('alice'), undo));
  await assertSucceeds(updateDoc(at('bob'), undo));
  await assertSucceeds(updateDoc(at('alice'), check('alice')));
  await assertFails(updateDoc(at('bob'), undo));
});
