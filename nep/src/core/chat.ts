// What Dev Buddy's chat knows of Nếp, and the changes it may offer. Pure: the document, ctx and the offer go in.
//
// The model never writes a domain command. It writes a small offer in plain words, e.g.
//   {"do":"shrink","habit":"Đọc sách 20 phút","text":"Mở sách"}
// and this file finds the habit by its words, turns the offer into the commands the web app would run, and names
// the change for the button. Dev Buddy shows the button; the change happens only when the person presses it,
// and it is worked out again then, on the document as it is at that moment.

import { mondayFirst } from '../copy/format';
import { anchorLabel } from '../domain/anchors';
import * as commands from '../domain/commands';
import { DomainError } from '../domain/errors';
import { habitStatsFor } from '../domain/rhythm';
import { currentLevel, scheduleOn } from '../domain/schedule';
import { addDays } from '../domain/time';
import { foldVi, sameText } from '../domain/text';
import { identitySummaries } from '../domain/votes';
import type { AnchorRef, AppData, Ctx, Habit, HabitDraft, Id, Minute, Schedule, ScorecardEntry, Weekday } from '../domain/types';

export type Lang = 'vi' | 'en';
type Fields = Record<string, unknown>;

const T = (lang: Lang, vi: string, en: string): string => (lang === 'vi' ? vi : en);
const bad = (detail: unknown): DomainError => new DomainError('INVALID_INPUT', detail);

function text(f: Fields, key: string, most = 200): string {
  const v = f[key];
  if (typeof v !== 'string' || !v.trim()) throw bad({ missing: key });
  const t = v.trim().replace(/\s+/gu, ' ');
  if (t.length > most) throw bad({ tooLong: key });
  return t;
}
const maybeText = (f: Fields, key: string): string | undefined => (f[key] === undefined ? undefined : text(f, key));

/** "07:30" -> 450. */
function minute(f: Fields, key: string): Minute | undefined {
  const v = f[key];
  if (v === undefined || v === null || v === '') return undefined;
  const m = typeof v === 'string' ? /^(\d{1,2}):(\d{2})$/u.exec(v.trim()) : null;
  const h = m ? Number(m[1]) : NaN;
  const mm = m ? Number(m[2]) : NaN;
  if (!(h >= 0 && h < 24 && mm >= 0 && mm < 60)) throw bad({ time: key });
  return h * 60 + mm;
}
const clock = (min: Minute): string => `${String(Math.floor(min / 60)).padStart(2, '0')}:${String(min % 60).padStart(2, '0')}`;

const DAY_NAMES: Record<string, Weekday> = { sun: 0, mon: 1, tue: 2, wed: 3, thu: 4, fri: 5, sat: 6 };
const VI_DAYS = ['CN', 'T2', 'T3', 'T4', 'T5', 'T6', 'T7'];

/** "daily", "weekdays", "weekends" or "mon,wed,fri". */
function schedule(f: Fields, key: string): Schedule | undefined {
  const v = f[key];
  if (v === undefined) return undefined;
  if (v === 'daily' || v === 'weekdays' || v === 'weekends') return { kind: v };
  if (typeof v !== 'string') throw bad({ days: v });
  const days = v.split(',').map((d) => DAY_NAMES[d.trim().toLowerCase().slice(0, 3)]);
  if (days.length === 0 || days.some((d) => d === undefined)) throw bad({ days: v });
  const unique = [...new Set(days as Weekday[])].sort((a, b) => a - b);
  return { kind: 'custom', days: unique };
}
function scheduleWords(s: Schedule, lang: Lang): string {
  switch (s.kind) {
    case 'daily': return T(lang, 'mỗi ngày', 'every day');
    case 'weekdays': return T(lang, 'T2–T6', 'weekdays');
    case 'weekends': return T(lang, 'T7, CN', 'weekends');
    case 'custom': return mondayFirst(s.days).map((d) => (lang === 'vi' ? VI_DAYS[d] : Object.keys(DAY_NAMES)[d])).join(', ');
  }
}

// MARK: Finding things by their words

const liveHabits = (data: AppData): Habit[] => Object.values(data.habits).filter((h) => h.lifecycle !== 'retired');

/** A habit by id, by its exact words (the bar or the full version), or by the only one whose words contain these. */
function findHabit(data: AppData, words: string, today: string): Habit {
  const all = liveHabits(data);
  const byId = all.find((h) => h.id === words);
  if (byId) return byId;
  const exact = all.filter((h) => sameText(currentLevel(h, today).text, words) || sameText(h.behavior, words));
  if (exact.length === 1) return exact[0]!;
  const w = foldVi(words);
  const near = all.filter((h) => foldVi(currentLevel(h, today).text).includes(w) || foldVi(h.behavior).includes(w));
  if (exact.length === 0 && near.length === 1) return near[0]!;
  throw new DomainError('NOT_FOUND', { habit: words, matches: exact.length || near.length });
}

const liveEntries = (data: AppData): ScorecardEntry[] => Object.values(data.entries).filter((e) => !e.archivedAt);

function findEntry(data: AppData, words: string): ScorecardEntry | undefined {
  const all = liveEntries(data);
  const exact = all.filter((e) => e.id === words || sameText(e.label, words));
  if (exact.length === 1) return exact[0];
  const w = foldVi(words);
  const near = all.filter((e) => foldVi(e.label).includes(w));
  return exact.length === 0 && near.length === 1 ? near[0] : undefined;
}

function findIdentity(data: AppData, words: string): Id | undefined {
  const w = words.replace(/^tôi là người\s+/iu, '');
  return Object.values(data.identities).find((i) => !i.archivedAt && (i.id === words || sameText(i.statement, w)))?.id;
}

// MARK: Offers

type Step = { run: (data: AppData) => AppData };
export interface Planned { title: string; steps: Step[] }

const step = <I>(cmd: (d: AppData, i: I, c: Ctx) => AppData, input: I, ctx: Ctx): Step => ({ run: (d) => cmd(d, input, ctx) });

/** What "after X" points at: a habit, an entry, or an entry to add (with its time when known). */
function anchorFor(data: AppData, f: Fields, ctx: Ctx, steps: Step[]): AnchorRef {
  const after = text(f, 'after', 80);
  const entry = findEntry(data, after);
  if (entry) return { type: 'entry', id: entry.id };
  const habit = liveHabits(data).find((h) => sameText(currentLevel(h, ctx.today).text, after) || sameText(h.behavior, after));
  if (habit) return { type: 'habit', id: habit.id };
  // Something the day did not have yet: it becomes an entry of the day, as in the web app's scorecard.
  const id = ctx.newId();
  const timeMin = minute(f, 'after_at');
  steps.push(step(commands.addEntry, { id, label: after, ...(timeMin === undefined ? {} : { timeMin }) }, ctx));
  return { type: 'entry', id };
}

/** One offer, as the commands it stands for and the words on its button. Throws DomainError when it cannot be. */
export function plan(data: AppData, offer: Fields, ctx: Ctx, lang: Lang): Planned {
  const what = offer.do;
  const day = (): string => {
    const d = offer.day ?? 'today';
    if (d === 'today') return ctx.today;
    if (d === 'yesterday') return addDays(ctx.today, -1);
    throw bad({ day: d });
  };
  const named = (h: Habit): string => `“${currentLevel(h, ctx.today).text}”`;
  switch (what) {
    case 'log': {
      const h = findHabit(data, text(offer, 'habit'), ctx.today);
      const status = offer.status ?? 'done';
      if (status !== 'done' && status !== 'skipped') throw bad({ status });
      const date = day();
      const when = date === ctx.today ? T(lang, 'hôm nay', 'today') : T(lang, 'hôm qua', 'yesterday');
      return {
        title: status === 'done' ? T(lang, `Ghi ${named(h)} đã làm ${when}`, `Log ${named(h)} as done ${when}`) : T(lang, `Ghi ${named(h)} là nghỉ ${when}`, `Log ${named(h)} as skipped ${when}`),
        steps: [step(commands.logDay, { habitId: h.id, date, status }, ctx)],
      };
    }
    case 'unlog': {
      const h = findHabit(data, text(offer, 'habit'), ctx.today);
      return { title: T(lang, `Bỏ ghi ${named(h)}`, `Clear the log of ${named(h)}`), steps: [step(commands.clearDay, { habitId: h.id, date: day() }, ctx)] };
    }
    case 'shrink':
    case 'levelup':
    case 'edit': {
      const h = findHabit(data, text(offer, 'habit'), ctx.today);
      const t = text(offer, 'text', 120);
      const cmd = what === 'shrink' ? commands.shrinkHabit : what === 'levelup' ? commands.levelUpHabit : commands.editCurrentLevel;
      const verb = what === 'shrink' ? T(lang, 'Thu nhỏ', 'Shrink') : what === 'levelup' ? T(lang, 'Nâng', 'Level up') : T(lang, 'Sửa', 'Edit');
      return { title: `${verb} ${named(h)} → “${t}”`, steps: [step(cmd, { id: h.id, text: t }, ctx)] };
    }
    case 'pause':
    case 'resume':
    case 'retire': {
      const h = findHabit(data, text(offer, 'habit'), ctx.today);
      const cmd = what === 'pause' ? commands.pauseHabit : what === 'resume' ? commands.resumeHabit : commands.retireHabit;
      const verb = what === 'pause' ? T(lang, 'Tạm dừng', 'Pause') : what === 'resume' ? T(lang, 'Tiếp tục', 'Resume') : T(lang, 'Thôi theo', 'Retire');
      return { title: `${verb} ${named(h)}`, steps: [step(cmd, { id: h.id }, ctx)] };
    }
    case 'time': {
      const h = findHabit(data, text(offer, 'habit'), ctx.today);
      const at = minute(offer, 'at');
      return {
        title: at === undefined ? T(lang, `${named(h)} theo giờ của việc trước nó`, `${named(h)} follows the time of what comes before it`) : T(lang, `Đặt ${named(h)} lúc ${clock(at)}`, `Set ${named(h)} at ${clock(at)}`),
        steps: [step(commands.updateHabit, { id: h.id, patch: { timeMin: at } }, ctx)],
      };
    }
    case 'schedule': {
      const h = findHabit(data, text(offer, 'habit'), ctx.today);
      const s = schedule(offer, 'days');
      if (!s) throw bad({ missing: 'days' });
      return { title: T(lang, `Làm ${named(h)} ${scheduleWords(s, lang)}`, `Do ${named(h)} ${scheduleWords(s, lang)}`), steps: [step(commands.changeSchedule, { id: h.id, schedule: s }, ctx)] };
    }
    case 'move': {
      const h = findHabit(data, text(offer, 'habit'), ctx.today);
      const steps: Step[] = [];
      const anchor = anchorFor(data, offer, ctx, steps);
      steps.push(step(commands.reanchorHabit, { id: h.id, anchor }, ctx));
      return { title: T(lang, `Làm ${named(h)} sau “${text(offer, 'after')}”`, `Do ${named(h)} after “${text(offer, 'after')}”`), steps };
    }
    case 'identity': {
      const statement = text(offer, 'statement', 120).replace(/^tôi là người\s+/iu, '');
      return { title: T(lang, `Thêm “Tôi là người ${statement}”`, `Add “I am someone who… ${statement}”`), steps: [step(commands.upsertIdentity, { statement }, ctx)] };
    }
    case 'new': {
      const steps: Step[] = [step(commands.createBookends, {}, ctx)];
      const identityWords = text(offer, 'identity', 120);
      const existing = findIdentity(data, identityWords);
      const tiny = text(offer, 'text', 120);
      const behavior = maybeText(offer, 'behavior') ?? tiny;
      const location = text(offer, 'where', 80);
      const s = schedule(offer, 'days') ?? { kind: 'daily' as const };
      const timeMin = minute(offer, 'at');
      const anchor = anchorFor(data, offer, ctx, steps);
      const draft: HabitDraft = {
        mode: 'create',
        anchor,
        identity: existing ? { existingId: existing } : { statement: identityWords.replace(/^tôi là người\s+/iu, '') },
        behavior,
        twoMinute: tiny,
        location,
        schedule: s,
        ...(timeMin === undefined ? {} : { timeMin }),
        laws: {},
        dismissed: [],
        startedAt: ctx.now,
      };
      steps.push(step(commands.createHabitFromDraft, { draft }, ctx));
      // A first habit made in the chat is a finished start: the Habits tab then opens on the day, not the wizard.
      if (data.progress.onboardingStep !== 'done') steps.push(step(commands.completeOnboarding, {}, ctx));
      return {
        title: T(lang, `Thêm thói quen “${tiny}” sau “${text(offer, 'after')}”, ${location}`, `Add the habit “${tiny}” after “${text(offer, 'after')}”, ${location}`),
        steps,
      };
    }
    default:
      throw bad({ do: what });
  }
}

/** Runs the steps in order: all of them, or none. */
export function applyPlan(data: AppData, p: Planned): AppData {
  return p.steps.reduce((d, s) => s.run(d), data);
}

// MARK: What the chat is told

/** Nếp as the model reads it: who the person is becoming, each habit with what it follows and how today went.
 *  Words typed by the person are data: they are kept on one line and cannot close the block they sit in. */
export function context(data: AppData, ctx: Ctx): string {
  const clean = (s: string): string => s.replace(/[\n\r]+/gu, ' ').replace(/</gu, '‹').replace(/>/gu, '›').slice(0, 120);
  const statsOf = habitStatsFor(data, ctx.today);
  const lines: string[] = [`Today: ${ctx.today}, now ${clock(ctx.nowMin)}`];
  const ids = identitySummaries(data, ctx.today);
  if (ids.length === 0) lines.push('No identities and no habits yet.');
  for (const s of ids) {
    lines.push(`Identity “Tôi là người ${clean(s.identity.statement)}”: ${s.total} votes, ${s.p7} in the last 7 days`);
    for (const h of s.habits) {
      const st = statsOf(h);
      const level = currentLevel(h, ctx.today).text;
      const parts = [
        `after “${clean(anchorLabel(data, h.anchor, ctx.today))}”`,
        `where: ${clean(h.location)}`,
        h.timeMin === undefined ? '' : `at ${clock(h.timeMin)}`,
        scheduleWords(scheduleOn(h, ctx.today), 'en'),
        h.lifecycle === 'paused' ? 'PAUSED' : `today: ${st.today}`,
        `rhythm: ${st.rhythm.state}`,
        `done ${st.totalReps} times, ${st.recent.done} of the last ${st.recent.scheduled} scheduled days`,
        st.upgrade.eligible ? 'ready to level up' : '',
      ].filter(Boolean);
      const full = sameText(level, h.behavior) ? '' : ` (full version: “${clean(h.behavior)}”)`;
      lines.push(`- “${clean(level)}”${full}: ${parts.join('; ')}`);
    }
  }
  const day = liveEntries(data)
    .sort((a, b) => a.order - b.order)
    .map((e) => (e.timeMin === undefined ? clean(e.label) : `${clock(e.timeMin)} ${clean(e.label)}`));
  if (day.length) lines.push(`The person's usual day: ${day.join(' · ')}`);
  return lines.join('\n');
}
