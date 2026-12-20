import { useEffect, useState } from 'react';
import { logicalToday, minutesOf } from '../domain/time';
import type { Ctx, DateKey, Minute } from '../domain/types';
import { newId } from './ids';

// The only place that reads the real clock. Tests (and screenshots) can pin it with setFixedNow.

let fixedNow: Date | null = null;
const listeners = new Set<() => void>();

export function setFixedNow(d: Date | null): void {
  fixedNow = d ? new Date(d.getTime()) : null;
  listeners.forEach((l) => l());
}

export function currentDate(): Date {
  return fixedNow ? new Date(fixedNow.getTime()) : new Date();
}

export function nowParts(dayStartMin: Minute): { now: Date; today: DateKey; nowMin: Minute } {
  const now = currentDate();
  return { now, today: logicalToday(now, dayStartMin), nowMin: minutesOf(now) };
}

export function makeCtx(dayStartMin: Minute): Ctx {
  const { now, today, nowMin } = nowParts(dayStartMin);
  return { now: now.toISOString(), today, nowMin, tzOffsetMin: -now.getTimezoneOffset(), newId };
}

/** { today, nowMin }, refreshed every 30 s (aligned to the minute), on becoming visible, and when pinned. */
export function useClock(dayStartMin: Minute): { today: DateKey; nowMin: Minute } {
  const read = () => {
    const p = nowParts(dayStartMin);
    return { today: p.today, nowMin: p.nowMin };
  };
  const [state, setState] = useState(read);

  useEffect(() => {
    const refresh = () =>
      setState((prev) => {
        const next = read();
        return prev.today === next.today && prev.nowMin === next.nowMin ? prev : next;
      });
    refresh();
    let interval: ReturnType<typeof setInterval> | undefined;
    const msToMinute = 60_000 - (currentDate().getTime() % 60_000);
    const timeout = setTimeout(() => {
      refresh();
      interval = setInterval(refresh, 30_000);
    }, msToMinute);
    const onVisible = () => {
      if (document.visibilityState === 'visible') refresh();
    };
    document.addEventListener('visibilitychange', onVisible);
    listeners.add(refresh);
    return () => {
      clearTimeout(timeout);
      if (interval) clearInterval(interval);
      document.removeEventListener('visibilitychange', onVisible);
      listeners.delete(refresh);
    };
    // read() depends only on dayStartMin
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [dayStartMin]);

  return state;
}
