export type Lang = 'vi' | 'en';

/** The page's language: Dev Buddy's own (Habits/HabitTab.swift sets APP_LANG before the page runs, and loads the
 *  page again when it changes). A browser, and the rules run by the app, are Vietnamese. */
export const LANG: Lang = (globalThis as { APP_LANG?: unknown }).APP_LANG === 'en' ? 'en' : 'vi';
