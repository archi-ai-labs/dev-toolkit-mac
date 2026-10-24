import { checkInKey } from '../../domain/rhythm';
import { addDays, weekStart } from '../../domain/time';
import type { AppData, DateKey, Id } from '../../domain/types';
import type { WeekDay } from '../../ui/WeekDots';

/** This week, Monday first, for one person: a day is done when any of their habits was done on it,
 *  retired habits included, since what was done is never taken back. */
export function identityWeek(data: AppData, identityId: Id, today: DateKey): WeekDay[] {
  const habits = Object.values(data.habits).filter((h) => h.identityId === identityId);
  const monday = weekStart(today);
  return Array.from({ length: 7 }, (_, i) => {
    const date = addDays(monday, i);
    return { date, isToday: date === today, done: habits.some((h) => data.checkIns[checkInKey(h.id, date)]?.status === 'done') };
  });
}
