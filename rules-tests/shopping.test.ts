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
  runTransaction,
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
});
afterAll(async () => {
  await env.cleanup();
});

type Data = Record<string, unknown>;

const alice = () => env.authenticatedContext('alice').firestore();
const now = () => serverTimestamp();

/** The app's maxBatchWrites (app/lib/data/shopping_repository.dart). */
const maxBatchWrites = 200;

/** Documents as the app writes them. */
const list = (over: Data = {}): Data => ({
  kind: 'shopping',
  title: 'Grocery',
  ownerUid: 'alice',
  defaultAisleOrder: [],
  folderPos: { alice: { folderId: null, position: 1024 } },
  newFor: [],
  sharedWith: [],
  createdAt: now(),
  updatedAt: now(),
  ...over,
});
const aisle = (over: Data = {}): Data => ({ name: 'Produce', createdAt: now(), updatedAt: now(), ...over });
const remembered = (over: Data = {}): Data => ({ name: 'Milk', lastUsed: now(), ...over });
const entry = (over: Data = {}): Data => ({
  name: 'Milk',
  aisleId: '',
  note: '',
  checked: false,
  position: 1024,
  addedBy: 'alice',
  checkedBy: '',
  createdAt: now(),
  updatedAt: now(),
  ...over,
});
const check = (uid: string): Data => ({
  checked: true,
  checkedAt: serverTimestamp(),
  checkedBy: uid,
  updatedAt: serverTimestamp(),
});
const undo = { checked: false, checkedAt: deleteField(), checkedBy: '', updatedAt: serverTimestamp() };

/** The three subcollections, with a valid new document and a valid change for each. */
const children: [string, () => Data, Data][] = [
  ['aisles', aisle, { name: 'Veg', updatedAt: now() }],
  ['rememberedItems', remembered, { name: 'milk', lastUsed: now() }],
  ['shoppingEntries', entry, { note: '2 cans', updatedAt: now() }],
];

const seedList = (over: Data = {}) => seed(env, 'pages/p', list(over));
const checkedByBob = (): Data => entry({ checked: true, checkedAt: new Date(), checkedBy: 'bob' });

for (const [name, valid, change] of children) {
  test(`${name}: the owner reads and writes; another member and a stranger can't`, async () => {
    await seedList();
    const path = `pages/p/${name}`;
    await assertSucceeds(setDoc(doc(alice(), `${path}/x`), valid()));
    await assertSucceeds(getDoc(doc(alice(), `${path}/x`)));
    await assertSucceeds(getDocs(collection(alice(), path)));
    await assertSucceeds(updateDoc(doc(alice(), `${path}/x`), change));
    for (const uid of ['bob', 'stranger']) {
      const db = env.authenticatedContext(uid).firestore();
      await assertFails(getDoc(doc(db, `${path}/x`)));
      await assertFails(getDocs(collection(db, path)));
      await assertFails(setDoc(doc(db, `${path}/y`), valid()));
      await assertFails(updateDoc(doc(db, `${path}/x`), change));
      await assertFails(deleteDoc(doc(db, `${path}/x`)));
    }
    await assertSucceeds(deleteDoc(doc(alice(), `${path}/x`)));
  });

  test(`${name}: an owner who is no longer a member is refused`, async () => {
    await seed(env, 'pages/p', list({ ownerUid: 'stranger' }));
    await seed(env, `pages/p/${name}/x`, valid());
    const db = env.authenticatedContext('stranger').firestore();
    await assertFails(getDoc(doc(db, `pages/p/${name}/x`)));
    await assertFails(updateDoc(doc(db, `pages/p/${name}/x`), change));
    await assertFails(deleteDoc(doc(db, `pages/p/${name}/x`)));
  });

  test(`${name}: nothing is written under a missing page, or under a note`, async () => {
    await assertFails(setDoc(doc(alice(), `pages/none/${name}/x`), valid()));
    await seed(env, 'pages/n', { kind: 'note', ownerUid: 'alice' });
    await assertFails(setDoc(doc(alice(), `pages/n/${name}/x`), valid()));
  });

  test(`${name}: writes under a trashed list still land`, async () => {
    await seedList({ deletedAt: new Date() });
    await assertSucceeds(setDoc(doc(alice(), `pages/p/${name}/x`), valid()));
    await assertSucceeds(updateDoc(doc(alice(), `pages/p/${name}/x`), change));
  });

  test(`${name}: unknown fields, and a name that isn't text, are refused`, async () => {
    await seedList();
    const ref = doc(alice(), `pages/p/${name}/x`);
    await assertFails(setDoc(ref, { ...valid(), colour: 'red' }));
    await assertFails(setDoc(ref, { ...valid(), name: 7 }));
    const noName = valid();
    delete noName.name;
    await assertFails(setDoc(ref, noName));
    await assertSucceeds(setDoc(ref, valid()));
    await assertFails(updateDoc(ref, { ...change, colour: 'red' }));
  });
}

test('an aisle has no storeIds', async () => {
  await seedList();
  await assertFails(setDoc(doc(alice(), 'pages/p/aisles/x'), aisle({ storeIds: [] })));
});

test('storeIds is a list, on entries and remembered items', async () => {
  await seedList();
  for (const [name, valid] of [['shoppingEntries', entry], ['rememberedItems', remembered]] as const) {
    await assertSucceeds(setDoc(doc(alice(), `pages/p/${name}/some`), valid({ storeIds: ['s1'] })));
    await assertSucceeds(setDoc(doc(alice(), `pages/p/${name}/none`), valid({ storeIds: [] })));
    await assertFails(setDoc(doc(alice(), `pages/p/${name}/bad`), valid({ storeIds: 's1' })));
  }
});

test('an entry made before stores can still be edited, checked, undone and tagged', async () => {
  await seedList();
  await seed(env, 'pages/p/shoppingEntries/e', entry());
  const ref = doc(alice(), 'pages/p/shoppingEntries/e');
  await assertSucceeds(updateDoc(ref, { note: '2 cans', updatedAt: now() }));
  await assertSucceeds(updateDoc(ref, check('alice')));
  await assertSucceeds(updateDoc(ref, undo));
  await assertSucceeds(updateDoc(ref, { storeIds: arrayUnion('s1'), updatedAt: now() }));
});

test('two phones tagging the same thing both keep their tag', async () => {
  await seedList();
  await seed(env, 'pages/p/shoppingEntries/e', entry());
  const item = doc(alice(), 'pages/p/shoppingEntries/e');
  const known = doc(alice(), 'pages/p/rememberedItems/i-milk');
  const write = async (storeIds: unknown) => {
    await assertSucceeds(updateDoc(item, { storeIds, updatedAt: now() }));
    await assertSucceeds(setDoc(known, remembered({ storeIds }), { merge: true }));
  };
  const expectTags = async (tags: string[]) => {
    for (const ref of [item, known]) expect((await getDoc(ref)).data()?.storeIds).toEqual(tags);
  };
  await write(arrayUnion('s1'));
  await write(arrayUnion('s2'));
  await expectTags(['s1', 's2']);
  await write(arrayRemove('s1'));
  await expectTags(['s2']);
});

test('ruleAisle is set at creation only', async () => {
  await seedList();
  const made = doc(alice(), 'pages/p/aisles/starter');
  const own = doc(alice(), 'pages/p/aisles/own');
  await assertSucceeds(setDoc(made, aisle({ ruleAisle: 'produce' })));
  await assertSucceeds(setDoc(own, aisle()));
  await assertFails(setDoc(doc(alice(), 'pages/p/aisles/bad'), aisle({ ruleAisle: 7 })));
  await assertFails(updateDoc(made, { ruleAisle: 'dairy-eggs', updatedAt: now() }));
  await assertFails(updateDoc(made, { ruleAisle: deleteField(), updatedAt: now() }));
  await assertFails(updateDoc(own, { ruleAisle: 'produce', updatedAt: now() }));
  await assertSucceeds(updateDoc(made, { name: 'Veg', updatedAt: now() }));
});

test('createdAt never changes on an aisle or an entry', async () => {
  await seedList();
  await seed(env, 'pages/p/aisles/a', aisle());
  await seed(env, 'pages/p/shoppingEntries/e', entry());
  await assertFails(updateDoc(doc(alice(), 'pages/p/aisles/a'), { createdAt: new Date(0) }));
  await assertFails(updateDoc(doc(alice(), 'pages/p/shoppingEntries/e'), { createdAt: new Date(0) }));
});

test('an entry needs every field, each of its type', async () => {
  await seedList();
  const ref = doc(alice(), 'pages/p/shoppingEntries/e');
  for (const key of Object.keys(entry())) {
    const missing = entry();
    delete missing[key];
    await assertFails(setDoc(ref, missing));
  }
  for (const bad of [{ aisleId: null }, { note: 7 }, { position: 'first' }, { checked: 'no' }]) {
    await assertFails(setDoc(ref, entry(bad)));
  }
});

test('addedBy is me on a private list and never changes; an entry starts unchecked', async () => {
  await seedList();
  const ref = doc(alice(), 'pages/p/shoppingEntries/e');
  await assertFails(setDoc(ref, entry({ addedBy: 'bob' })));
  await assertFails(setDoc(ref, entry({ checked: true, checkedAt: now(), checkedBy: 'alice' })));
  await assertFails(setDoc(ref, entry({ checkedBy: 'alice' })));
  await assertFails(setDoc(ref, entry({ checkedAt: now() })));
  await assertSucceeds(setDoc(ref, entry()));
  await assertFails(updateDoc(ref, { addedBy: 'bob', updatedAt: now() }));
});

test('check then undo is accepted, and a checked entry can still be edited', async () => {
  await seedList();
  await seed(env, 'pages/p/shoppingEntries/e', entry());
  const ref = doc(alice(), 'pages/p/shoppingEntries/e');
  await assertSucceeds(updateDoc(ref, check('alice')));
  await assertSucceeds(updateDoc(ref, { note: '2 lb', updatedAt: now() }));
  await assertSucceeds(updateDoc(ref, undo));
  expect((await getDoc(ref)).data()).toMatchObject({ checked: false, checkedBy: '', note: '2 lb' });
});

test('checking an entry someone else has checked is refused, and so is undoing it', async () => {
  await seedList();
  await seed(env, 'pages/p/shoppingEntries/e', checkedByBob());
  const ref = doc(alice(), 'pages/p/shoppingEntries/e');
  await assertFails(updateDoc(ref, check('alice')));
  await assertFails(updateDoc(ref, undo));
});

test('a check is mine, at the server time, and changes all three fields', async () => {
  await seedList();
  await seed(env, 'pages/p/shoppingEntries/e', entry());
  const ref = doc(alice(), 'pages/p/shoppingEntries/e');
  await assertFails(updateDoc(ref, { ...check('alice'), checkedAt: new Date(0) }));
  await assertFails(updateDoc(ref, check('bob')));
  await assertFails(updateDoc(ref, { checked: true, updatedAt: now() }));
  await assertFails(updateDoc(ref, { checkedBy: 'alice', updatedAt: now() }));
  await assertSucceeds(updateDoc(ref, check('alice')));
  await assertFails(updateDoc(ref, { checked: false, updatedAt: now() }));
});

test('two phones making the same remembered item, in either order, keep the aisle', async () => {
  await seedList();
  const withAisle = remembered({ aisleId: 'a1' });
  for (const [id, writes] of [
    ['i-first', [withAisle, remembered()]],
    ['i-second', [remembered(), withAisle]],
  ] as const) {
    const ref = doc(alice(), `pages/p/rememberedItems/${id}`);
    for (const data of writes) await assertSucceeds(setDoc(ref, data, { merge: true }));
    expect((await getDoc(ref)).data()?.aisleId).toBe('a1');
  }
});

test('a remembered item has no createdAt, needs lastUsed, and its aisleId is text', async () => {
  await seedList();
  const ref = doc(alice(), 'pages/p/rememberedItems/i-milk');
  await assertFails(setDoc(ref, remembered({ createdAt: now() }), { merge: true }));
  await assertFails(setDoc(ref, { name: 'Milk' }, { merge: true }));
  await assertFails(setDoc(ref, remembered({ aisleId: null }), { merge: true }));
});

test('the query for checked entries is accepted', async () => {
  await seedList();
  await seed(env, 'pages/p/shoppingEntries/e', checkedByBob());
  const found = await assertSucceeds(
    getDocs(query(collection(alice(), 'pages/p/shoppingEntries'), where('checked', '==', true))),
  );
  expect(found.size).toBe(1);
});

// Batches at real size. The rules look the page and the member up once per batch, so one
// list's batch stays under Firestore's limit on lookups however many writes it holds.
test('a list is created in one batch with its 10 starter aisles', async () => {
  const db = alice();
  const batch = writeBatch(db);
  batch.set(doc(db, 'pages/p'), list());
  for (let i = 0; i < 10; i++) batch.set(doc(db, `pages/p/aisles/a${i}`), aisle({ ruleAisle: `r${i}` }));
  await assertSucceeds(batch.commit());
});

test('an aisle is added to a list and to its order in one batch', async () => {
  await seedList();
  const add = (db: ReturnType<typeof alice>) => {
    const batch = writeBatch(db);
    batch.set(doc(db, 'pages/p/aisles/new'), aisle());
    batch.update(doc(db, 'pages/p'), { defaultAisleOrder: arrayUnion('new'), updatedAt: now() });
    return batch.commit();
  };
  await assertFails(add(env.authenticatedContext('bob').firestore()));
  await assertSucceeds(add(alice()));
  expect((await getDoc(doc(alice(), 'pages/p'))).data()?.defaultAisleOrder).toEqual(['new']);
});

test("a converted 100-line note's list is created in one batch", async () => {
  const db = alice();
  const batch = writeBatch(db);
  batch.set(doc(db, 'pages/p'), list());
  for (let i = 0; i < 10; i++) batch.set(doc(db, `pages/p/aisles/a${i}`), aisle({ ruleAisle: `r${i}` }));
  for (let i = 0; i < 100; i++) batch.set(doc(db, `pages/p/shoppingEntries/e${i}`), entry());
  await assertSucceeds(batch.commit());
});

test('a 250-item list is created in a full batch, then the rest', async () => {
  const db = alice();
  const first = writeBatch(db);
  first.set(doc(db, 'pages/p'), list());
  for (let i = 0; i < 10; i++) first.set(doc(db, `pages/p/aisles/a${i}`), aisle({ ruleAisle: `r${i}` }));
  const inFirst = maxBatchWrites - 11;
  for (let i = 0; i < inFirst; i++) first.set(doc(db, `pages/p/shoppingEntries/e${i}`), entry());
  await assertSucceeds(first.commit());
  const rest = writeBatch(db);
  for (let i = inFirst; i < 250; i++) rest.set(doc(db, `pages/p/shoppingEntries/e${i}`), entry());
  await assertSucceeds(rest.commit());
});

test('50 day-old checked items are deleted in one batch, 3 of them already gone', async () => {
  await seedList();
  await Promise.all(
    Array.from({ length: 47 }, (_, i) => seed(env, `pages/p/shoppingEntries/e${i}`, checkedByBob())),
  );
  const db = alice();
  const batch = writeBatch(db);
  for (let i = 0; i < 50; i++) batch.delete(doc(db, `pages/p/shoppingEntries/e${i}`));
  await assertSucceeds(batch.commit());
});

test('a full purge batch under a trashed list is accepted', async () => {
  await seedList({ deletedAt: new Date() });
  await Promise.all(
    Array.from({ length: maxBatchWrites }, (_, i) => seed(env, `pages/p/rememberedItems/i-${i}`, remembered())),
  );
  // As the app does it: a transaction that first checks the list is still in Trash.
  const db = alice();
  await assertSucceeds(
    runTransaction(db, async (tx) => {
      expect((await tx.get(doc(db, 'pages/p'))).data()?.deletedAt).toBeDefined();
      for (let i = 0; i < maxBatchWrites; i++) tx.delete(doc(db, `pages/p/rememberedItems/i-${i}`));
    }),
  );
  expect((await getDocs(collection(db, 'pages/p/rememberedItems'))).size).toBe(0);
});

test('a list and its children are not deleted in one batch, but children first then the page', async () => {
  await seedList({ deletedAt: daysAgo(31) });
  await seed(env, 'pages/p/aisles/a', aisle());
  const db = alice();
  const batch = writeBatch(db);
  batch.delete(doc(db, 'pages/p/aisles/a'));
  batch.delete(doc(db, 'pages/p'));
  await assertFails(batch.commit());
  await assertSucceeds(deleteDoc(doc(db, 'pages/p/aisles/a')));
  await assertSucceeds(deleteDoc(doc(db, 'pages/p')));
});
