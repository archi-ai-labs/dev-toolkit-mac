import { Fragment, useEffect, useId, useState, type ReactNode } from 'react';
import { paths, useNav } from '../../app/routes';
import { formatDateNumeric } from '../../copy/format';
import { vi } from '../../copy/vi';
import type { Rating, RunDiff, RunDiffRow } from '../../domain/types';
import { useRunDiff } from '../../store/selectors';
import { Button } from '../../ui/Button';
import { cx } from '../../ui/cx';
import { Screen, SectionHeading, StepHeader } from '../../ui/Layout';
import s from './RunDiff.module.css';

const d = vi.scorecardRun.diff;
const whyHref = paths.aboutCard('nhin');

const spoken = (r: Rating | null) => (r ? vi.common.ratingSpoken[r] : vi.onboarding.rate.unrated);
const glyph = (r: Rating | null) => (r ? vi.common.ratingGlyph[r] : '');

/** The rating line first, then what else is true of the entry: a rename, a plan on it. */
function entryLines(row: RunDiffRow, rating: string): string[] {
  const lines = [rating];
  if (row.previousLabel !== undefined) lines.push(d.renamed(row.previousLabel));
  if (row.plan === 'live') lines.push(d.planLive);
  else if (row.plan === 'ended') lines.push(d.planEnded);
  return lines;
}

const anyChange = (diff: RunDiff) =>
  diff.changed.length + diff.added.length + diff.gone.length > 0 ||
  diff.habitsAdded.length + diff.habitsRetired.length + diff.plansStarted.length > 0;

/** One Mục heading and the plain list it names. Rows are text, never buttons (SPEC §14.4 S3). */
function Group({ heading, children }: { heading: string; children: ReactNode }) {
  const id = useId();
  return (
    <div>
      <SectionHeading id={id}>{heading}</SectionHeading>
      <ul className={s.list} aria-labelledby={id}>
        {children}
      </ul>
    </div>
  );
}

/** A row reads as its label followed by its sub lines; the mark in front is decoration. */
function Row({ mark, label, lines = [] }: { mark: ReactNode; label: string; lines?: readonly string[] }) {
  return (
    <li className={s.row}>
      <span className={s.mark} aria-hidden="true">
        {mark}
      </span>
      <span className={s.text}>
        <span className={s.label}>{label}</span>
        {lines.map((line) => (
          <Fragment key={line}>
            {' '}
            <span className={s.sub}>{line}</span>
          </Fragment>
        ))}
      </span>
    </li>
  );
}

/** S3 Ngày bình thường đã đổi thế nào (#/scorecard/runs/:id), full screen (SPEC §14.4 S3). Compares
 *  one stored run with the run before it: the ratings that changed, the entries that joined or left
 *  the day, how many stayed, and the habits and plans that started or ended in between. Awareness,
 *  never a score: no before or after count sits next to another, and entries use Mực and Chì only. The
 *  one Mực tím is the square of a habit the user built.
 *
 *  Guard, checked once on mount: an unknown run replaces to Bản thân. S3 is pushed right above the
 *  screen it returns to (the re-run's hand-off unwinds S1 and S2 first, the history list pushes it), so
 *  Xong and ‹ Quay lại are one history step back; with no history, Bản thân takes its place. */
export function RunDiffScreen({ id }: { id: string }) {
  const { go, back } = useNav();
  const view = useRunDiff(id);
  const [unknownAtOpen] = useState(() => view === undefined);
  useEffect(() => {
    if (unknownAtOpen) go(paths.identities, { replace: true });
  }, [go, unknownAtOpen]);

  if (unknownAtOpen || !view) return null;

  const { diff, previous } = view;
  const first = diff.first || previous === undefined;
  const leave = () => back(paths.identities);
  const { after } = diff;

  return (
    <Screen
      title={d.title}
      titleSize="question"
      focusTitle
      focusKey={id}
      header={<StepHeader onBack={leave} />}
      lead={first ? d.first : d.lead(formatDateNumeric(previous.on))}
      footer={<Button onClick={leave}>{d.done}</Button>}
    >
      <div className={s.content}>
        {first ? (
          <p className={s.counts}>{vi.onboarding.counts(after.plus, after.minus, after.neutral, after.unrated)}</p>
        ) : anyChange(diff) ? (
          <>
            {diff.changed.length > 0 && (
              <Group heading={d.changed}>
                {diff.changed.map((r) => (
                  <Row
                    key={r.id}
                    mark={glyph(r.to)}
                    label={r.label}
                    lines={entryLines(r, d.fromTo(spoken(r.from), spoken(r.to)))}
                  />
                ))}
              </Group>
            )}
            {diff.added.length > 0 && (
              <Group heading={d.added}>
                {diff.added.map((r) => (
                  <Row key={r.id} mark={glyph(r.to)} label={r.label} lines={entryLines(r, d.addedRating(spoken(r.to)))} />
                ))}
              </Group>
            )}
            {diff.gone.length > 0 && (
              <Group heading={d.gone}>
                {diff.gone.map((r) => (
                  <Row key={r.id} mark={glyph(r.from)} label={r.label} lines={entryLines(r, d.from(spoken(r.from)))} />
                ))}
              </Group>
            )}
            {diff.habitsAdded.length > 0 && (
              <Group heading={d.habitsAdded}>
                {diff.habitsAdded.map((h) => (
                  <Row key={h.id} mark={<span className={s.square} />} label={h.text} />
                ))}
              </Group>
            )}
            {diff.habitsRetired.length > 0 && (
              <Group heading={d.habitsRetired}>
                {diff.habitsRetired.map((h) => (
                  <Row key={h.id} mark={<span className={cx(s.square, s.retired)} />} label={h.text} />
                ))}
              </Group>
            )}
            {diff.plansStarted.length > 0 && (
              <Group heading={d.plansStarted}>
                {diff.plansStarted.map((p) => (
                  <Row key={p.id} mark="" label={d.plansStartedRow(p.label)} />
                ))}
              </Group>
            )}
            {diff.unchanged > 0 && <p className={s.unchanged}>{d.unchanged(diff.unchanged)}</p>}
          </>
        ) : (
          <p className={s.nothing}>{d.nothing}</p>
        )}

        {!first && <p className={s.note}>{d.note}</p>}
        <a
          className={s.link}
          href={`#${whyHref}`}
          onClick={(e) => {
            e.preventDefault();
            go(whyHref);
          }}
        >
          {d.why}
        </a>
      </div>
    </Screen>
  );
}
