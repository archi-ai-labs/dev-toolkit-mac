import { vi } from '../../copy/vi';
import { reasonLine } from '../../copy/sentences';
import type { AnchorRef } from '../../domain/types';
import { RowButton } from '../../ui/Layout';
import { useStartHabit } from '../wizard/start';
import { useFirstHabitAnchors } from './flow';
import s from './AnchorSuggestions.module.css';

export interface AnchorSuggestionsProps {
  /** Called after the wizard has been started from a row. */
  onPicked?: () => void;
  /** Called first, before the wizard starts; O5 uses it to finish onboarding so the App guard lets
   *  the wizard route through. */
  onBeforeStart?: () => void;
  /** Replaces the built-in start (useStartHabit()({ anchor })) for a caller that has to navigate first,
   *  e.g. the home sheet, which leaves its own history entry before the wizard opens. */
  onPick?: (anchor: AnchorRef) => void;
}

/** The ranked first-habit anchor list (rankFirstHabitAnchors, 3 rows with reasonLine) used by O5 and by
  the home "Gợi ý chỗ gắn" sheet. Tapping a row calls useStartHabit()({ anchor }) (or onPick) then onPicked?.().
  With nothing eligible it shows the "Chưa có việc nào diễn ra mỗi ngày…" line instead. */
export function AnchorSuggestions(props: AnchorSuggestionsProps) {
  const candidates = useFirstHabitAnchors();
  const startHabit = useStartHabit();

  if (candidates.length === 0) return <p className={s.empty}>{vi.onboarding.summary.noAnchors}</p>;

  return (
    <ul className={s.list}>
      {candidates.map((c) => {
        const reason = reasonLine(c);
        return (
          <li key={`${c.ref.type}:${c.ref.id}`}>
            <RowButton
              label={c.label}
              sub={reason || undefined}
              chevron
              onClick={() => {
                props.onBeforeStart?.();
                if (props.onPick) props.onPick(c.ref);
                else startHabit({ anchor: c.ref });
                props.onPicked?.();
              }}
            />
          </li>
        );
      })}
    </ul>
  );
}
