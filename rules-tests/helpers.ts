import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

import { initializeTestEnvironment, type RulesTestEnvironment } from '@firebase/rules-unit-testing';

/** A test environment on the running Firestore emulator, loaded with ../firestore.rules. */
export async function setup(): Promise<RulesTestEnvironment> {
  const rules = readFileSync(fileURLToPath(new URL('../firestore.rules', import.meta.url)), 'utf8');
  return initializeTestEnvironment({
    projectId: 'demo-lists',
    firestore: { rules },
  });
}
