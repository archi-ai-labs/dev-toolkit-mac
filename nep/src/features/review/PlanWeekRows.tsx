import { useId } from 'react';
import { paths } from '../../app/routes';
import { planWeekLine } from '../../copy/reviewLines';
import { vi } from '../../copy/vi';
import type { WeekSummary } from '../../domain/types';
import { RowButton, SectionHeading } from '../../ui/Layout';
import { returnAttr, type OpenFromReview } from './returnTo';
import styles from './review.module.css';

const r = vi.review;

/** R1 "Đang bớt" (SPEC §14.4 R1): each live plan's week as avoidances, slip cue notes and a pointer,
 *  never a slip count. Mực and Chì only: the plan sits on an observed entry. A plan whose review is due
 *  opens B3 directly, any other its sheet B1. */
export function PlanWeekRows({ plans, onOpen }: { plans: WeekSummary['plans']; onOpen: OpenFromReview }) {
  const headingId = useId();
  return (
    <section className={styles.section} aria-labelledby={headingId}>
      <SectionHeading id={headingId}>{r.plansHeading}</SectionHeading>
      <ul className={styles.list}>
        {plans.map((p) => {
          const key = `plan:${p.plan.id}`;
          const to = p.reviewDue ? paths.breakReflect(p.plan.id) : paths.breakPlan(p.plan.id);
          return (
            <li key={p.plan.id} {...returnAttr(key)}>
              <RowButton label={r.plan.row(p.entry.label)} sub={planWeekLine(p)} chevron onClick={() => onOpen(to, key)} />
            </li>
          );
        })}
      </ul>
    </section>
  );
}
