import { defineConfig } from 'vitest/config';

// One emulator is shared by every test file, so files run one at a time.
export default defineConfig({
  test: {
    fileParallelism: false,
    testTimeout: 15000,
  },
});
