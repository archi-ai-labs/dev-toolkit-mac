import { useMemo } from 'react';
import { paths, useNav } from '../../app/routes';
import { formatMin } from '../../copy/format';
import { placePhrase } from '../../copy/sentences';
import { vi } from '../../copy/vi';
import { avoidedTotal, livePlanFor } from '../../domain/breakPlan';
import type { AppData, BreakPlan, ScorecardEntry } from '../../domain/types';
import { useData, useSortedEntries } from '../../store/selectors';
import { EmptyState, RowButton, Screen, StepHeader } from '../../ui/Layout';
import { useStartBreak } from './start';
import shared from '../wizard/shared.module.css';

/** "{06:32}, ở {phòng ngủ}", leaving out what the entry does not have. */
function pickSub(e: ScorecardEntry): string | undefined {
  const time = e.timeMin === undefined ? '' : formatMin(e.timeMin);
  const place = placePhrase(e.location) ? vi.breakPlan.cuePlace(e.location ?? '') : '';
  if (time && place) return vi.breakPlan.pickSub(time, place);
  return time || place || undefined;
}

interface PickRow {
  entry: ScorecardEntry;
  plan?: BreakPlan;
}

/** Non-bookend '−' entries in day order, with their live plan when there is one. */
function pickRows(data: AppData, sorted: readonly ScorecardEntry[]): PickRow[] {
  return sorted
    .filter((e) => !e.role && e.rating === '-')
    .map((entry) => ({ entry, plan: livePlanFor(data, entry.id) }));
}

/** B0 Chọn việc muốn bớt (#/break/pick). SPEC §13.4 B0. */
export function PickScreen() {
  const t = vi.breakPlan;
  const data = useData();
  const sorted = useSortedEntries();
  const { go, back } = useNav();
  const startBreak = useStartBreak();
  const rows = useMemo(() => pickRows(data, sorted), [data, sorted]);

  return (
    <Screen
      title={t.pickTitle}
      focusTitle
      header={<StepHeader onBack={() => back(paths.aboutCard('bot'))} />}
      lead={rows.length > 0 ? t.pickLead : undefined}
    >
      {rows.length === 0 ? (
        <EmptyState text={t.pickEmpty} action={{ label: t.pickRate, onClick: () => go(paths.editDayRate) }} />
      ) : (
        <ul className={shared.list}>
          {rows.map(({ entry, plan }) => (
            <li key={entry.id}>
              <RowButton
                label={entry.label}
                sub={plan ? t.pickLive(avoidedTotal(plan)) : pickSub(entry)}
                chevron
                onClick={() => (plan ? go(paths.breakPlan(plan.id)) : startBreak(entry.id))}
              />
            </li>
          ))}
        </ul>
      )}
    </Screen>
  );
}
