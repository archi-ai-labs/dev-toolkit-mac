import { useId, useMemo } from 'react';
import { paths, useNav } from '../../app/routes';
import { vi } from '../../copy/vi';
import { completeOnboarding } from '../../domain/commands';
import { ratingCounts } from '../../domain/scorecard';
import type { Rating } from '../../domain/types';
import { requestPersist } from '../../platform/device';
import { apply } from '../../store/appStore';
import { useSortedEntries } from '../../store/selectors';
import { Button } from '../../ui/Button';
import { cx } from '../../ui/cx';
import { Screen, SectionHeading, VisuallyHidden } from '../../ui/Layout';
import { ActionRow, ActionRows } from '../../ui/SheetPages';
import { useStartBreak } from '../break/start';
import { AnchorSuggestions } from './AnchorSuggestions';
import { Confetti, Jar } from './art';
import { useFirstHabitAnchors } from './flow';
import s from './Summary.module.css';

// Best effort: the browser may refuse, and nothing depends on the answer.
const askPersistentStorage = () => void requestPersist().catch(() => false);

/** Names on the "Bớt một việc đi ngược" row; the rest are counted. */
const CUT_DOWN_NAMES = 3;

const RATINGS: readonly Rating[] = ['+', '=', '-'];

function Tile({ value, label, glyph }: { value: number; label: string; glyph?: string }) {
  return (
    <div className={s.tile}>
      <span className={cx(s.number, value === 0 && s.zero)}>{value}</span>
      <span className={s.label}>
        {glyph && <span className={s.glyph}>{glyph}</span>}
        {label}
      </span>
    </div>
  );
}

/** O5 Một ngày của bạn (#/onboarding/summary). SPEC §4 O5. */
export function Summary() {
  const t = vi.onboarding.summary;
  const nav = useNav();
  const headingId = useId();
  const sorted = useSortedEntries();
  const startBreak = useStartBreak();
  const hasSuggestions = useFirstHabitAnchors().top.length > 0;

  // The bookends are neither counted nor offered to cut down, as on the pick screen (B0).
  const listed = useMemo(() => sorted.filter((e) => !e.role), [sorted]);
  const counts = useMemo(() => ratingCounts(Object.fromEntries(listed.map((e) => [e.id, e]))), [listed]);
  const minus = useMemo(() => listed.filter((e) => e.rating === '-'), [listed]);
  const rated = counts.plus + counts.neutral + counts.minus > 0;
  const tileValue: Record<Rating, number> = { '+': counts.plus, '=': counts.neutral, '-': counts.minus };

  // Leaving any way ends onboarding first: the App guard only lets '/' and what opens over it through
  // once onboardingStep is 'done'. Ngày goes under whatever opens next, so its Quay lại lands there.
  const finish = () => apply(completeOnboarding, {});
  const leave = (then?: () => void) => {
    finish();
    nav.go(paths.today, { replace: true });
    then?.();
    askPersistentStorage();
  };

  // One entry needs no choosing, so its plan opens straight away; two or more go to the pick screen.
  const cutDown = () =>
    leave(() => {
      const [only, ...others] = minus;
      if (only && others.length === 0) startBreak(only.id);
      else nav.go(paths.breakPick);
    });
  const names = minus
    .slice(0, CUT_DOWN_NAMES)
    .map((e) => e.label)
    .join(', ');

  return (
    <Screen
      title={t.title}
      titleSize="question"
      focusTitle
      lead={
        <div className={s.counts}>
          <VisuallyHidden>{vi.onboarding.counts(counts.plus, counts.minus, counts.neutral, counts.unrated)}</VisuallyHidden>
          {/* The three jars of the rating step, poured again with what went into each. */}
          <div className={cx(s.tiles, !rated && s.single)} aria-hidden="true">
            {rated &&
              RATINGS.map((r) => (
                <div key={r} className={s.jarTile}>
                  <span className={s.jar}>
                    <Jar count={tileValue[r]} tone={r === '+' ? 'violet' : 'pencil'} pour />
                  </span>
                  <span className={s.label}>
                    <span className={s.glyph}>{vi.common.ratingGlyph[r]}</span>
                    {vi.today.entry.ratingShort[r]}
                  </span>
                </div>
              ))}
            {counts.unrated > 0 && <Tile value={counts.unrated} label={t.unrated} />}
          </div>
          {rated && <Confetti />}
        </div>
      }
    >
      <section className={s.attach} aria-labelledby={headingId}>
        <SectionHeading id={headingId}>{t.attachTitle}</SectionHeading>
        <AnchorSuggestions
          onBeforeStart={finish}
          onPicked={askPersistentStorage}
          onEditDay={() => leave(() => nav.go(paths.editDay))}
        />
      </section>

      {minus.length > 0 && (
        <div className={s.cutDown}>
          <ActionRows>
            <ActionRow
              title={t.cutDown}
              sub={t.cutDownNames(names, Math.max(0, minus.length - CUT_DOWN_NAMES))}
              onClick={cutDown}
            />
          </ActionRows>
        </div>
      )}

      {/* A way out, not the main action, unless there is nothing above to pick. */}
      <div className={s.exit}>
        <Button variant={hasSuggestions ? 'text' : 'primary'} onClick={() => leave()}>
          {t.seeDay}
        </Button>
      </div>
    </Screen>
  );
}
