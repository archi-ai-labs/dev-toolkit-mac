import type { Id } from './types';

// Records are plain objects, so a lookup by a name Object.prototype answers to ('constructor',
// 'toString', '__proto__', …) finds an inherited member instead of undefined. Validation refuses such
// ids in documents; a route param or other outside id goes through `own`.

/** True for a name every plain object already answers to. No stored id may be one. */
export const isInheritedName = (s: string): boolean => s in Object.prototype;

/** rec[id] when the record itself holds `id`, else undefined: '#/habit/constructor' finds no habit. */
export const own = <T>(rec: Readonly<Record<Id, T>>, id: Id): T | undefined =>
  Object.hasOwn(rec, id) ? rec[id] : undefined;
