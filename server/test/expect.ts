// Een klein `expect` in de stijl van Jest/Vitest bovenop de ingebouwde testrunner van Node,
// zodat de tests geen npm-pakketten nodig hebben. Draai ze met `npm test` (of `node --test`).

import assert from "node:assert/strict";
export { beforeEach, describe, it } from "node:test";

function matches(actual: unknown, expected: unknown): boolean {
  if (expected !== null && typeof expected === "object") {
    if (actual === null || typeof actual !== "object") return false;
    return Object.entries(expected).every(([k, v]) => matches((actual as Record<string, unknown>)[k], v));
  }
  return Object.is(actual, expected);
}

function throwsWith(fn: () => unknown, expected?: string | (new (...a: never[]) => unknown)): boolean {
  try {
    fn();
  } catch (e) {
    if (expected === undefined) return true;
    if (typeof expected === "string") return String((e as Error)?.message ?? e).includes(expected);
    return e instanceof expected;
  }
  return false;
}

export function expect<T>(actual: T) {
  const api = {
    toBe: (expected: unknown) => assert.strictEqual(actual, expected),
    toEqual: (expected: unknown) => assert.deepStrictEqual(actual, expected),
    toBeNull: () => assert.strictEqual(actual, null),
    toHaveLength: (n: number) => assert.strictEqual((actual as { length: number }).length, n),
    toContain: (item: unknown) =>
      assert.ok((actual as unknown as { includes(x: unknown): boolean }).includes(item), `${String(actual)} bevat ${String(item)} niet`),
    toMatchObject: (expected: object) => assert.ok(matches(actual, expected), `${JSON.stringify(actual)} past niet bij ${JSON.stringify(expected)}`),
    toBeLessThan: (n: number) => assert.ok((actual as number) < n, `${actual} is niet kleiner dan ${n}`),
    toThrow: (expected?: string | (new (...a: never[]) => unknown)) =>
      assert.ok(throwsWith(actual as () => unknown, expected), `verwachtte een fout ${String(expected ?? "")}`),
    not: {
      toContain: (item: unknown) =>
        assert.ok(!(actual as unknown as { includes(x: unknown): boolean }).includes(item), `bevat onverwacht ${String(item)}`),
      toHaveProperty: (key: string) => assert.ok(!(key in (actual as object)), `heeft onverwacht ${key}`),
    },
  };
  return api;
}
