// The one door from Dev Buddy (Swift, JavaScriptCore) into Nếp's pure domain. Built on its own into
// core-dist/nep-core.js as an IIFE that sets globalThis.NepCore (vite.core.config.ts).
//
// Every function takes and returns strings, so the Swift side never maps JS objects by hand:
// - a document goes in and out as the JSON of AppData;
// - every result is the JSON of { ok: true, ... } or { ok: false, code, detail }.
// Nothing here keeps state between calls, touches storage or the network, or reads anything but the clock.
// The host gives ids through globalThis.NepHost.uuid() when it has one (JavaScriptCore has no crypto).

import * as breakCommands from '../domain/breakCommands';
import * as commands from '../domain/commands';
import { emptyData } from '../domain/empty';
import { isDomainError } from '../domain/errors';
import { migrate } from '../domain/migrations';
import * as reflectCommands from '../domain/reflectCommands';
import { dayStatus, habitStatsFor, todayState } from '../domain/rhythm';
import { currentLevel } from '../domain/schedule';
import { makeDemoData } from '../domain/seed';
import { addDays, dayRel, logicalToday, minutesOf } from '../domain/time';
import { buildTimeline, nextUp } from '../domain/timeline';
import { anchorLabel } from '../domain/anchors';
import { applyPlan, context, plan, type Lang } from './chat';
import { identitySummaries } from '../domain/votes';
import type { AppData, Command, Ctx, Id } from '../domain/types';

export const CORE_VERSION = 1;

type Result = { ok: true; [k: string]: unknown } | { ok: false; code: string; detail?: unknown };

const host = globalThis as { NepHost?: { uuid?: () => string }; crypto?: Crypto };

function newId(): Id {
  const uuid = host.NepHost?.uuid;
  if (typeof uuid === 'function') return uuid();
  const c = host.crypto;
  if (typeof c?.randomUUID === 'function') return c.randomUUID();
  throw new Error('no id source');
}

/** `nowIso` pins the clock (tests); otherwise the real one. The JS Date uses the Mac's time zone. */
function makeCtx(data: AppData, nowIso?: string): Ctx {
  const now = nowIso ? new Date(nowIso) : new Date();
  if (Number.isNaN(now.getTime())) throw new TypeError('now');
  return {
    now: now.toISOString(),
    today: logicalToday(now, data.settings.dayStartMin),
    nowMin: minutesOf(now),
    tzOffsetMin: -now.getTimezoneOffset(),
    newId,
  };
}

function fail(e: unknown): Result {
  if (isDomainError(e)) return { ok: false, code: e.code, detail: e.detail };
  return { ok: false, code: 'INTERNAL', detail: e instanceof Error ? e.message : String(e) };
}

function guard(f: () => Result): string {
  try {
    return JSON.stringify(f());
  } catch (e) {
    return JSON.stringify(fail(e));
  }
}

function parseDoc(json: string): AppData {
  return migrate(JSON.parse(json));
}

// Every command, by name. Written out, not discovered, so a helper exported next to them never becomes
// one; nepCore.test.ts checks this list against the modules. Which of them the chat may offer is decided
// on the Swift side.
const c = commands;
const b = breakCommands;
const r = reflectCommands;
const COMMANDS = {
  createBookends: c.createBookends, addEntry: c.addEntry, updateEntry: c.updateEntry, moveEntry: c.moveEntry,
  placeEntryByTime: c.placeEntryByTime, rateEntry: c.rateEntry, archiveEntry: c.archiveEntry,
  moveChildren: c.moveChildren, finishListing: c.finishListing, finishRating: c.finishRating,
  setOnboardingStep: c.setOnboardingStep, completeOnboarding: c.completeOnboarding,
  upsertIdentity: c.upsertIdentity, archiveIdentity: c.archiveIdentity, restoreIdentity: c.restoreIdentity,
  createHabitFromDraft: c.createHabitFromDraft, updateHabit: c.updateHabit, editCurrentLevel: c.editCurrentLevel,
  logDay: c.logDay, clearDay: c.clearDay, setSize: c.setSize, shrinkHabit: c.shrinkHabit,
  levelUpHabit: c.levelUpHabit, changeSchedule: c.changeSchedule, reanchorHabit: c.reanchorHabit,
  pauseHabit: c.pauseHabit, resumeHabit: c.resumeHabit, retireHabit: c.retireHabit, addTask: c.addTask,
  completeTask: c.completeTask, uncompleteTask: c.uncompleteTask, ackRhythm: c.ackRhythm,
  dismissBackfill: c.dismissBackfill, markAway: c.markAway, declineAway: c.declineAway,
  answerReminderAsk: c.answerReminderAsk, dismissBackupReminder: c.dismissBackupReminder,
  markExported: c.markExported, updateSettings: c.updateSettings,
  createBreakPlan: b.createBreakPlan, updateBreakPlan: b.updateBreakPlan, addPlanTask: b.addPlanTask,
  completePlanTask: b.completePlanTask, uncompletePlanTask: b.uncompletePlanTask, removePlanTask: b.removePlanTask,
  logAvoided: b.logAvoided, unlogAvoided: b.unlogAvoided, logSlip: b.logSlip, clearSlip: b.clearSlip,
  ackSlipCheck: b.ackSlipCheck, recordPlanReview: b.recordPlanReview, snoozePlanReview: b.snoozePlanReview,
  endBreakPlan: b.endBreakPlan,
  setFeel: r.setFeel, recordWeeklyReview: r.recordWeeklyReview, dismissWeeklyReview: r.dismissWeeklyReview,
  recordScorecardRun: r.recordScorecardRun,
} as unknown as Record<string, Command<unknown>>;

/** Names of the commands `run` accepts. */
export function commandNames(): string {
  return JSON.stringify(Object.keys(COMMANDS).sort());
}

/** A new, empty document. */
export function empty(nowIso?: string): string {
  return guard(() => {
    const now = nowIso ? new Date(nowIso) : new Date();
    return { ok: true, data: emptyData(now.toISOString()) };
  });
}

/** The sample document the web app shows under "Xem thử với dữ liệu mẫu". */
export function demo(nowIso?: string): string {
  return guard(() => {
    const blank = emptyData(new Date(0).toISOString());
    const ctx = makeCtx(blank, nowIso);
    return { ok: true, data: makeDemoData(ctx.today, newId, ctx.now) };
  });
}

/** A stored document, migrated to the current schema and checked. `migrated`: store it back. */
export function load(json: string): string {
  return guard(() => {
    const raw: unknown = JSON.parse(json);
    const data = migrate(raw);
    const from = (raw as { schemaVersion?: unknown }).schemaVersion;
    return { ok: true, data, migrated: from !== data.schemaVersion };
  });
}

/** Runs one command. `changed: false` means the document is the same and need not be saved.
 *  The new document carries rev + 1 and updatedAt, as the web app's store stamps it. */
export function run(docJson: string, name: string, inputJson: string, nowIso?: string): string {
  return guard(() => {
    const cmd = Object.prototype.hasOwnProperty.call(COMMANDS, name) ? COMMANDS[name] : undefined;
    if (!cmd) return { ok: false, code: 'UNKNOWN_COMMAND', detail: name };
    const data = parseDoc(docJson);
    const ctx = makeCtx(data, nowIso);
    const next = cmd(data, JSON.parse(inputJson) as unknown, ctx);
    if (next === data) return { ok: true, changed: false, data };
    // Checked again, so a command can never hand the host a document the loader would refuse.
    const stamped = migrate({ ...next, rev: data.rev + 1, updatedAt: ctx.now });
    return { ok: true, changed: true, data: stamped };
  });
}

/** Today's habits in the words the chat needs, and `day`: the same habits in the order of the day, each at its own
 *  time or the one its anchor gives it (`past`: that time has gone by). `next`: the one to do now. */
export function today(docJson: string, nowIso?: string): string {
  return guard(() => {
    const data = parseDoc(docJson);
    const ctx = makeCtx(data, nowIso);
    const statsOf = habitStatsFor(data, ctx.today);
    const identities = data.identities;
    const habits = identitySummaries(data, ctx.today).flatMap((s) => s.habits);
    const items = buildTimeline(data, ctx.today, ctx.nowMin, { expandedRuns: new Set(), stats: statsOf });
    const rel = (min: number) => dayRel(min, data.settings.dayStartMin);
    return {
      ok: true,
      today: ctx.today,
      nowMin: ctx.nowMin,
      next: nextUp(items),
      day: items.flatMap((it) =>
        it.kind === 'habit'
          ? [{ id: it.habit.id, atMin: it.timeMin, past: it.timeMin !== undefined && rel(it.timeMin) < rel(ctx.nowMin) }]
          : it.kind === 'orphans'
            ? it.habits.map((o) => ({ id: o.habit.id, atMin: o.habit.timeMin, past: false }))
            : [],
      ),
      habits: habits.map((h) => {
        const st = statsOf(h);
        return {
          id: h.id,
          text: currentLevel(h, ctx.today).text,
          behavior: h.behavior,
          identity: identities[h.identityId]?.statement,
          after: anchorLabel(data, h.anchor, ctx.today),
          timeMin: h.timeMin,
          lifecycle: h.lifecycle,
          today: st.today,
          rhythm: st.rhythm.state,
          totalReps: st.totalReps,
          recent: st.recent,
          // The last seven days, oldest first, for the week grid: dayStatus before today, todayState for today.
          week: [6, 5, 4, 3, 2, 1, 0].map((back) =>
            back === 0
              ? todayState(h, data.checkIns, ctx.today)
              : dayStatus(h, data.checkIns, addDays(ctx.today, -back), ctx.today, data.settings.backfillDays),
          ),
        };
      }),
    };
  });
}

/** Each "Tôi là người…" with its habits and how many times they were done. */
export function identities(docJson: string, nowIso?: string): string {
  return guard(() => {
    const data = parseDoc(docJson);
    const ctx = makeCtx(data, nowIso);
    return {
      ok: true,
      identities: identitySummaries(data, ctx.today).map((s) => ({
        id: s.identity.id,
        statement: s.identity.statement,
        desiredOutcome: s.identity.desiredOutcome,
        total: s.total,
        p7: s.p7,
        p30: s.p30,
        habits: s.habits.map((h) => ({ id: h.id, text: currentLevel(h, ctx.today).text, lifecycle: h.lifecycle })),
      })),
    };
  });
}

/** Nếp in words for the chat's system prompt. */
export function chatContext(docJson: string, nowIso?: string): string {
  return guard(() => {
    const data = parseDoc(docJson);
    return { ok: true, text: context(data, makeCtx(data, nowIso)) };
  });
}

/** An offer the chat made (chat.ts), worked out on this document: the words for its button and the document it
 *  would make. Nothing is kept: the host saves `data` only when the person presses the button, after asking again. */
export function offer(docJson: string, offerJson: string, lang: string, nowIso?: string): string {
  return guard(() => {
    const data = parseDoc(docJson);
    const ctx = makeCtx(data, nowIso);
    const fields: unknown = JSON.parse(offerJson);
    if (typeof fields !== 'object' || fields === null || Array.isArray(fields)) return { ok: false, code: 'INVALID_INPUT', detail: 'offer' };
    const p = plan(data, fields as Record<string, unknown>, ctx, lang === 'en' ? 'en' : ('vi' satisfies Lang));
    const next = applyPlan(data, p);
    if (next === data) return { ok: true, title: p.title, changed: false, data };
    const stamped = migrate({ ...next, rev: data.rev + 1, updatedAt: ctx.now });
    return { ok: true, title: p.title, changed: true, data: stamped };
  });
}
