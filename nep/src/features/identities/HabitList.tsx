import { useRef } from 'react';
import { paths } from '../../app/routes';
import { vi } from '../../copy/vi';
import { capitalizeFirst, planSentence } from '../../copy/sentences';
import { anchorKindOf, anchorLabel } from '../../domain/anchors';
import { resumeHabit } from '../../domain/commands';
import { checkInKey } from '../../domain/rhythm';
import { currentLevel } from '../../domain/schedule';
import type { AppData, DateKey, Habit } from '../../domain/types';
import { apply } from '../../store/appStore';
import { useData, useToday } from '../../store/selectors';
import { Button } from '../../ui/Button';
import { cx } from '../../ui/cx';
import { Icon } from '../../ui/Icon';
import { AppLink } from './AppLink';
import s from './HabitList.module.css';

/** "Sau khi pha cà phê, tôi sẽ mở sách, đọc 1 trang ở bàn ăn." An anchor that no longer resolves
 *  (an orphan after a damaged import) leaves just the action. */
function habitSentence(data: AppData, h: Habit, today: DateKey): string {
  const action = currentLevel(h, today).text;
  const anchor = anchorLabel(data, h.anchor, today);
  if (!anchor) return action;
  return planSentence({ kind: anchorKindOf(data, h.anchor), anchorLabel: anchor, action, location: h.location });
}

/** Habits as 48px rows linking to the habit sheet, each after a mark that is a filled check when it is
 *  done today. `brief` (Bản thân) names each by its current level; otherwise by its whole sentence. A
 *  paused habit says so and offers `Tiếp tục` right there. Renders nothing for an empty list. */
export function HabitList({ habits, label, brief }: { habits: readonly Habit[]; label: string; brief?: boolean }) {
  const data = useData();
  const { today } = useToday();
  if (habits.length === 0) return null;
  return (
    <ul className={s.list} aria-label={label}>
      {habits.map((h) => {
        const level = currentLevel(h, today).text;
        return (
          <HabitItem
            key={h.id}
            habit={h}
            sentence={brief ? capitalizeFirst(level) : habitSentence(data, h, today)}
            level={level}
            doneToday={data.checkIns[checkInKey(h.id, today)]?.status === 'done'}
          />
        );
      })}
    </ul>
  );
}

function HabitItem(props: { habit: Habit; sentence: string; level: string; doneToday: boolean }) {
  const { habit, sentence, level, doneToday } = props;
  const t = vi.identities;
  const linkRef = useRef<HTMLAnchorElement>(null);
  const paused = habit.lifecycle === 'paused';

  const resume = () => {
    // The button leaves with the pause; keep focus on the same row.
    linkRef.current?.focus();
    apply(resumeHabit, { id: habit.id });
  };

  return (
    <li className={s.item}>
      <AppLink ref={linkRef} to={paths.habit(habit.id)} className={s.link}>
        <span className={cx(s.mark, doneToday && s.markDone, paused && s.markPaused)} aria-hidden="true">
          {doneToday ? <Icon name="check" size={14} /> : null}
        </span>
        <span className={s.text}>
          <span className={s.sentence}>
            {sentence}
            {doneToday ? <span className="visually-hidden">, {t.doneToday}</span> : null}
          </span>
          {/* The space keeps the two parts apart in the link's accessible name. */}
          {paused && (
            <>
              {' '}
              <span className={s.paused}>{t.paused}</span>
            </>
          )}
        </span>
        <span className={s.chevron}>
          <Icon name="chevron" size={18} />
        </span>
      </AppLink>
      {paused && (
        <Button variant="text" className={s.resume} aria-label={t.resumeLabel(level)} onClick={resume}>
          {t.resume}
        </Button>
      )}
    </li>
  );
}
