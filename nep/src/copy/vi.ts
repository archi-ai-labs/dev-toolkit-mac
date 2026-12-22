// Every UI string, grouped by area. Components read `vi.<area>.<key>`; in English, copy/en.ts is laid over them.
import { en } from './en';
import { LANG } from './lang';
import { about } from './vi/about';
import { breakPlan } from './vi/breakPlan';
import { common } from './vi/common';
import { habit } from './vi/habit';
import { home } from './vi/home';
import { icons } from './vi/icons';
import { identities } from './vi/identities';
import { onboarding } from './vi/onboarding';
import { review } from './vi/review';
import { scorecardRun } from './vi/scorecardRun';
import { settings } from './vi/settings';
import { status } from './vi/status';
import { today } from './vi/today';
import { wizard } from './vi/wizard';

const base = {
  common,
  home,
  onboarding,
  today,
  wizard,
  habit,
  identities,
  settings,
  about,
  status,
  breakPlan,
  review,
  scorecardRun,
  icons,
} as const;
export type Copy = typeof base;

/** Any part of the strings, in other words: a literal becomes any string, a function keeps its arguments. */
export type Words<T> = T extends string
  ? string
  : T extends (...args: infer A) => string
    ? (...args: A) => string
    : { readonly [K in keyof T]?: Words<T[K]> };

function over(under: unknown, words: unknown): unknown {
  if (words === undefined) return under;
  if (typeof words !== 'object' || words === null || Array.isArray(words)) return words;
  const out: Record<string, unknown> = { ...(under as Record<string, unknown>) };
  for (const [k, v] of Object.entries(words)) out[k] = over(out[k], v);
  return out;
}

export const inLang = (lang: 'vi' | 'en'): Copy => (lang === 'en' ? (over(base, en) as Copy) : base);
export const vi: Copy = inLang(LANG);
