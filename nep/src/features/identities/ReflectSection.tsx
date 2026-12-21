import { useId, useMemo, useState } from 'react';
import { paths, useNav } from '../../app/routes';
import { formatDateNumeric, formatDayMonth } from '../../copy/format';
import { vi } from '../../copy/vi';
import { canOpenReview, reviewWeek, type ReflectHistoryItem } from '../../domain/review';
import { latestRun } from '../../domain/scorecardRuns';
import { addDays } from '../../domain/time';
import type { DateKey } from '../../domain/types';
import { useData, useReflectHistory, useToday } from '../../store/selectors';
import { cx } from '../../ui/cx';
import { Icon } from '../../ui/Icon';
import { RowButton, SectionHeading } from '../../ui/Layout';
import { PageItem, PageItems } from '../../ui/SheetPages';
import { useOpenReview } from '../review/start';
import { useStartRerun } from '../scorecard/rerun';
import s from './IdentitiesScreen.module.css';

// Bản thân additions for v1.2 (SPEC §14.4 T2). Offered, never pushed: no badge or dot marks them
// (SPEC §14.1).

/** A week's bounds as the rows say them. A review week always ends on or before today (it is last
 *  week, or this week on its Sunday), so it runs the full Monday to Sunday. */
const weekBounds = (week: DateKey): [string, string] => [formatDayMonth(week), formatDayMonth(addDays(week, 6))];

/** "Nhìn lại tuần" at the top of Bản thân, under "Vì sao?": while the review week can open and has no
 *  saved review. It ignores reviewDismissedWeek on purpose: "Để sau" on Ngày, or leaving R1 unsaved,
 *  only quiets the pushed offer, and the toast says the review is still here. */
export function ReflectTopRow() {
  const t = vi.identities.reflect;
  const data = useData();
  const { today } = useToday();
  const openReview = useOpenReview();
  const week = reviewWeek(today);
  const shown = useMemo(() => !data.weeklyReviews[week] && canOpenReview(data, week, today), [data, week, today]);
  if (!shown) return null;
  return (
    <div className={s.reflectTop}>
      <PageItems>
        <PageItem
          href={paths.reviewWeek(week)}
          icon="week"
          title={t.topRow}
          sub={t.topSub(...weekBounds(week))}
          onOpen={() => openReview(week)}
        />
      </PageItems>
    </div>
  );
}

/** "Nhìn lại", after "Đang bớt" and before "Đã cất": the Scorecard re-run, then "Các lần trước". */
export function ReflectSection() {
  const t = vi.identities.reflect;
  const data = useData();
  const history = useReflectHistory();
  const startRerun = useStartRerun();
  const headingId = useId();
  const last = useMemo(() => latestRun(data), [data]);

  return (
    <section className={s.reflect} aria-labelledby={headingId}>
      <SectionHeading id={headingId}>{t.heading}</SectionHeading>
      <PageItems>
        <PageItem
          href={paths.rerun}
          icon="history"
          title={t.day}
          sub={last ? t.daySub(formatDateNumeric(last.on)) : t.dayNever}
          onOpen={startRerun}
        />
      </PageItems>
      {history.length > 0 && <HistoryGroup items={history} />}
    </section>
  );
}

/** "Các lần trước": the "Đã cất" disclosure, collapsed on every visit. Rows come in reflectHistory's
 *  order (newest first, a run before a week that ends on its date). A week reopens through
 *  useOpenReview so that a re-run started from it still unwinds to Bản thân; past weeks carry only
 *  what the user wrote, so the row names the dates and nothing else. */
function HistoryGroup({ items }: { items: readonly ReflectHistoryItem[] }) {
  const t = vi.identities.reflect;
  const { go } = useNav();
  const openReview = useOpenReview();
  const listId = useId();
  const [open, setOpen] = useState(false);

  return (
    <div>
      <h3 className={s.historyHeading}>
        <button
          type="button"
          className={s.disclosure}
          aria-expanded={open}
          aria-controls={listId}
          onClick={() => setOpen((o) => !o)}
        >
          <span>{t.history}</span>
          <span className={cx(s.caret, open && s.caretOpen)}>
            <Icon name="chevron" size={20} />
          </span>
        </button>
      </h3>
      <ul id={listId} className={s.historyList} hidden={!open}>
        {items.map((x) =>
          x.kind === 'week' ? (
            <li key={`week:${x.review.week}`}>
              <RowButton
                label={t.historyWeek(...weekBounds(x.review.week))}
                chevron
                onClick={() => openReview(x.review.week)}
              />
            </li>
          ) : (
            <li key={`run:${x.run.id}`}>
              <RowButton
                label={t.historyRun(formatDateNumeric(x.run.on))}
                chevron
                onClick={() => go(paths.scorecardRun(x.run.id))}
              />
            </li>
          ),
        )}
      </ul>
    </div>
  );
}
