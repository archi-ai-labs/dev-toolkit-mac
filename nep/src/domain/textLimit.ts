// How long a text a person types may be. Every free-text input stops at MAX_TEXT (maxLength), every
// command that stores text clamps to it, and an import cuts a longer value to it instead of refusing
// the file, so the app never holds a text its own restore would refuse. 20,000 is far above any real
// label or note, and it keeps the text helpers that run on each render of Ngày (autoIcon, the trims)
// cheap on a crafted file.

/** The longest free text the app stores, in code points. */
export const MAX_TEXT = 20_000;

/** `s` cut to its first `max` code points, so a surrogate pair is never split; `s` itself when it fits.
 *  The same cut as Array.from(s).slice(0, max).join(''), but it reads at most `max` code points of a
 *  string that may be megabytes long. A lone surrogate counts as one, as the string iterator does. */
export function clampText(s: string, max: number = MAX_TEXT): string {
  // A string never holds more code points than UTF-16 units, so one this short always fits.
  if (s.length <= max) return s;
  let end = 0;
  for (let n = 0; n < max && end < s.length; n++) end += (s.codePointAt(end) ?? 0) > 0xffff ? 2 : 1;
  return end === s.length ? s : s.slice(0, end);
}

/** A typed text as a command stores it: trimmed, at most MAX_TEXT code points, and trimmed again at
 *  the cut, the way reviewNote stores a review note. Empty when nothing but space was typed. */
export const storedText = (s: string): string => clampText(s.trim()).trimEnd();
