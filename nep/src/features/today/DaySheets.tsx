import { useEffect } from 'react';
import { basePath, useNav } from '../../app/routes';
import { own } from '../../domain/records';
import type { Id } from '../../domain/types';
import { useData } from '../../store/selectors';
import { PlanSheet } from '../break/PlanSheet';
import { HabitSheet } from '../habit/HabitSheet';
import { EntrySheet } from '../scorecard/EntrySheet';

/** A sheet over Hôm nay or Cả ngày; each is its own route, so back closes it (SPEC §3, §13.2). 'suggest' is the
 *  old #/suggest sheet, gone since the suggestions became marks on the day: the route only leads to Cả ngày. */
export type TodaySheet = { kind: 'entry' | 'habit' | 'break'; id: string } | { kind: 'suggest' };

/** The sheet the route asks for, over whichever of the two screens is under it. An id that is not there leads
 *  back to that screen. */
export function DaySheets({ sheet, returnFocus }: { sheet?: TodaySheet; returnFocus?: (entryId: Id) => HTMLElement | null }) {
  const { go, back } = useNav();
  const data = useData();
  const unknown =
    (sheet?.kind === 'habit' && own(data.habits, sheet.id) === undefined) ||
    (sheet?.kind === 'break' && own(data.breakPlans, sheet.id) === undefined);
  useEffect(() => {
    if (unknown) go(basePath(), { replace: true });
  }, [unknown, go]);

  const close = () => back(basePath());
  if (!sheet || unknown) return null;
  switch (sheet.kind) {
    case 'entry':
      return <EntrySheet key={sheet.id} id={sheet.id} onClose={close} />;
    case 'habit':
      return <HabitSheet key={sheet.id} id={sheet.id} onClose={close} />;
    case 'break':
      return <PlanSheet key={sheet.id} id={sheet.id} onClose={close} returnFocus={returnFocus} />;
    case 'suggest':
      return null;
  }
}
