import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

import { initializeTestEnvironment, type RulesTestEnvironment } from '@firebase/rules-unit-testing';
import { doc, setDoc } from 'firebase/firestore';

/** A test environment on the running Firestore emulator, loaded with ../firestore.rules. */
export async function setup(): Promise<RulesTestEnvironment> {
  const rules = readFileSync(fileURLToPath(new URL('../firestore.rules', import.meta.url)), 'utf8');
  return initializeTestEnvironment({
    projectId: 'demo-lists',
    firestore: { rules },
  });
}

/** Adds members/{uid}, the way the owner does in the console (rules disabled). */
export async function addMember(env: RulesTestEnvironment, uid: string): Promise<void> {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), `members/${uid}`), { name: uid, householdId: 'home' });
  });
}

/** Writes a document with rules disabled, for setting up what a test reads or changes. */
export async function seed(
  env: RulesTestEnvironment,
  path: string,
  data: Record<string, unknown>,
): Promise<void> {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), path), data);
  });
}

/** A `deletedAt` this many days back, for a page already in Trash. */
export const daysAgo = (days: number): Date => new Date(Date.now() - days * 24 * 60 * 60 * 1000);
