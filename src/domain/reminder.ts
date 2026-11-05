import { sleepEntry } from './scorecard';
import { diffDays } from './time';
import type { AppData, DateKey, ISODateTime, Minute } from './types';

// The evening reminder to open Nếp and log the day (SPEC §4 T3b). The app has no server and sends no
// notification: the phone's own calendar rings, from a file the user adds once. Nothing about the
// user's habits goes into the file, only the time and two short lines. No link to the app either: on
// an iPhone an https link opens Safari, whose storage is not the home-screen app's.

/** 21:30 when the day has no bed time. */
const FALLBACK_MIN: Minute = 21 * 60 + 30;
/** How long before bed the reminder rings by default. */
export const BEFORE_BED_MIN = 30;
/** The one-time card on Ngày waits until the first habit is this many days old. */
export const REMINDER_ASK_AFTER_DAYS = 3;

/** The time to show: the one the user set, else 30 minutes before the bed time of the normal day. */
export function reminderMin(data: AppData): { min: Minute; beforeBed: boolean } {
  if (data.settings.reminderMin !== undefined) return { min: data.settings.reminderMin, beforeBed: false };
  const bed = sleepEntry(data.entries)?.timeMin;
  if (bed === undefined) return { min: FALLBACK_MIN, beforeBed: false };
  return { min: (bed - BEFORE_BED_MIN + 1440) % 1440, beforeBed: true };
}

/** The one-time card on Ngày: once a habit has been around for three days, until it is answered or a
 *  time is set. Never in the demo. */
export function reminderAskDue(data: AppData, today: DateKey, demo: boolean): boolean {
  if (demo || data.progress.onboardingStep !== 'done') return false;
  if (data.settings.reminderMin !== undefined || data.progress.reminderAskedOn !== undefined) return false;
  const habits = Object.values(data.habits).filter((h) => h.lifecycle !== 'retired');
  return habits.some((h) => diffDays(today, h.startDate) >= REMINDER_ASK_AFTER_DAYS);
}

const pad = (n: number) => String(n).padStart(2, '0');

/** RFC 5545 TEXT: backslash, semicolon, comma and line breaks escaped. */
const text = (s: string) => s.replace(/[\\;,]/g, (c) => `\\${c}`).replace(/\r?\n/g, '\\n');

/** Lines longer than 75 octets continue on the next line after a space (RFC 5545 §3.1), never inside
 *  a UTF-8 character. */
function fold(line: string): string {
  const enc = new TextEncoder();
  const parts: string[] = [];
  let cur = '';
  let size = 0;
  for (const ch of line) {
    const n = enc.encode(ch).length;
    if (size + n > (parts.length === 0 ? 75 : 74)) {
      parts.push(cur);
      cur = '';
      size = 0;
    }
    cur += ch;
    size += n;
  }
  parts.push(cur);
  return parts.join('\r\n ');
}

/**
 * A calendar file with one event every day at `min`, from `today`, with an alert at its start.
 * - The start is floating local time (no zone), so 21:30 stays 21:30 wherever the phone is.
 * - The UID comes from the document's creation time and SEQUENCE grows with `now`, so a calendar that
 *   matches by UID keeps the newest file's time. Most import the file as a new event anyway, hence
 *   the hint to delete the old one first.
 */
export function reminderIcs(input: {
  min: Minute;
  today: DateKey;
  now: ISODateTime;
  createdAt: ISODateTime;
  title: string;
  /** The event's note: how to open the app. */
  note: string;
}): string {
  const { min, today, now, createdAt, title, note } = input;
  const stamp = now.replace(/[-:]/g, '').replace(/\.\d+/, '');
  const start = `${today.replace(/-/g, '')}T${pad(Math.floor(min / 60))}${pad(min % 60)}00`;
  const lines = [
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//Nep//Nhac ghi lai//VI',
    'CALSCALE:GREGORIAN',
    'BEGIN:VEVENT',
    `UID:nep-reminder-${createdAt.replace(/\D/g, '')}@nep.app`,
    `DTSTAMP:${stamp}`,
    `SEQUENCE:${Math.floor(Date.parse(now) / 60_000)}`,
    `DTSTART:${start}`,
    'DURATION:PT5M',
    'RRULE:FREQ=DAILY',
    `SUMMARY:${text(title)}`,
    `DESCRIPTION:${text(note)}`,
    'BEGIN:VALARM',
    'ACTION:DISPLAY',
    `DESCRIPTION:${text(title)}`,
    'TRIGGER:-PT0M',
    'END:VALARM',
    'END:VEVENT',
    'END:VCALENDAR',
  ];
  return `${lines.map(fold).join('\r\n')}\r\n`;
}
