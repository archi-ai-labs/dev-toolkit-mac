import { useEffect, useId, useMemo, useRef, useState } from 'react';
import { paths, useNav } from '../../app/routes';
import { vi } from '../../copy/vi';
import { upsertIdentity } from '../../domain/commands';
import { sameText } from '../../domain/text';
import type { Id, IdentitySummary } from '../../domain/types';
import { apply } from '../../store/appStore';
import { useData, useIdentitySummaries, usePlanSummaries, useToday, type PlanSummary } from '../../store/selectors';
import { Button } from '../../ui/Button';
import { cx } from '../../ui/cx';
import { Icon } from '../../ui/Icon';
import { IdentityText } from '../../ui/IdentityText';
import { Screen, SectionHeading } from '../../ui/Layout';
import { PageItem, PageItems } from '../../ui/SheetPages';
import { WeekDots, type WeekDay } from '../../ui/WeekDots';
import { useStartHabit } from '../wizard/start';
import { AppLink } from './AppLink';
import { HabitList } from './HabitList';
import s from './IdentitiesScreen.module.css';
import { ReflectSection, ReflectTopRow } from './ReflectSection';
import { StatementEditor, type StatementValue } from './StatementEditor';
import { identityWeek } from './week';

/** T2 Bạn đang trở thành (#/identities). SPEC §4 T2, with the v1.2 reflection rows (§14.4 T2). Each
 *  person is a card: the statement, every time one of their habits was done as a big number, this week's
 *  seven dots, and their habits with a check when done today. "Đang bớt" and "Nhìn lại" are items to
 *  tap, as on the sheets. */
export function IdentitiesScreen() {
  const t = vi.identities;
  const summaries = useIdentitySummaries();
  const plans = usePlanSummaries();
  const data = useData();
  const { today } = useToday();
  const startHabit = useStartHabit();
  const [adding, setAdding] = useState(false);

  const active = summaries.filter((x) => !x.identity.archivedAt);
  const archived = summaries.filter((x) => x.identity.archivedAt);

  // Live plans under the identity they serve; those with none (or an archived one) go to "Đang bớt".
  const { plansFor, unfiled } = useMemo(() => {
    const shown = new Set(summaries.filter((x) => !x.identity.archivedAt).map((x) => x.identity.id));
    const byIdentity = new Map<Id, PlanSummary[]>();
    const rest: PlanSummary[] = [];
    for (const p of plans) {
      const id = p.identity?.id;
      if (id !== undefined && shown.has(id)) byIdentity.set(id, [...(byIdentity.get(id) ?? []), p]);
      else rest.push(p);
    }
    return { plansFor: byIdentity, unfiled: rest };
  }, [plans, summaries]);

  const weeks = useMemo(() => {
    const out = new Map<Id, WeekDay[]>();
    for (const x of summaries) if (!x.identity.archivedAt) out.set(x.identity.id, identityWeek(data, x.identity.id, today));
    return out;
  }, [summaries, data, today]);

  // Opening or closing the inline form unmounts the control that had focus; this says where it goes.
  const statementLinks = useRef(new Map<Id, HTMLAnchorElement>());
  const addArea = useRef<HTMLDivElement>(null);
  const focusNext = useRef<Id | 'add' | null>(null);
  useEffect(() => {
    const target = focusNext.current;
    if (target === null) return;
    focusNext.current = null;
    if (target === 'add') addArea.current?.querySelector('button')?.focus();
    else statementLinks.current.get(target)?.focus();
  });

  const addIdentity = ({ statement }: StatementValue) => {
    const next = apply(upsertIdentity, { statement });
    const saved = Object.values(next.identities).find((i) => !i.archivedAt && sameText(i.statement, statement));
    focusNext.current = saved?.id ?? 'add';
    setAdding(false);
  };

  const cancelAdd = () => {
    focusNext.current = 'add';
    setAdding(false);
  };

  const editor = (
    <StatementEditor autoFocus submitLabel={vi.common.save} onSubmit={addIdentity} onCancel={cancelAdd} />
  );

  return (
    // No lead: the cards say it with numbers (2026-10-24: the paragraph on "phiếu" read as strange).
    <Screen title={t.title} wide>
      <div className={s.page}>
      <ReflectTopRow />

      {active.map((x) => (
        <IdentitySection
          key={x.identity.id}
          summary={x}
          week={weeks.get(x.identity.id) ?? []}
          plans={plansFor.get(x.identity.id) ?? []}
          linkRef={(el) => {
            if (el) statementLinks.current.set(x.identity.id, el);
            else statementLinks.current.delete(x.identity.id);
          }}
          onAddHabit={() => startHabit({ identity: { existingId: x.identity.id } })}
        />
      ))}

      <div ref={addArea} className={active.length === 0 ? s.empty : s.add}>
        {active.length === 0 && <p className={s.emptyText}>{t.empty}</p>}
        {adding ? (
          editor
        ) : active.length === 0 ? (
          <Button variant="primary" onClick={() => setAdding(true)}>
            {t.writeFirst}
          </Button>
        ) : (
          <Button variant="text" onClick={() => setAdding(true)}>
            <Icon name="plus" size={18} />
            {t.addIdentity}
          </Button>
        )}
      </div>

      {unfiled.length > 0 && <PlansGroup plans={unfiled} />}

      <ReflectSection />

      {archived.length > 0 && <ArchivedGroup archived={archived} />}
      </div>
    </Screen>
  );
}

interface IdentitySectionProps {
  summary: IdentitySummary;
  week: readonly WeekDay[];
  plans: readonly PlanSummary[];
  linkRef: (el: HTMLAnchorElement | null) => void;
  onAddHabit: () => void;
}

/** One person's card. The big number is Mực tím, like the habit sheet's: it counts what the user built. */
function IdentitySection({ summary, week, plans, linkRef, onAddHabit }: IdentitySectionProps) {
  const t = vi.identities;
  const headingId = useId();
  const { identity, habits, total } = summary;
  const days = week.filter((d) => d.done).length;

  return (
    <section className={s.identity} aria-labelledby={headingId}>
      <div className={s.head}>
        <h2 id={headingId} className={s.statement}>
          <AppLink ref={linkRef} to={paths.identity(identity.id)} className={s.statementLink}>
            <span className={s.statementText}>
              <IdentityText statements={[identity.statement]} period={false} />
            </span>
            <span className={s.chevron}>
              <Icon name="chevron" size={20} />
            </span>
          </AppLink>
        </h2>
        <p className={s.count}>
          <span className={cx(s.countNumber, total > 0 && s.countBuilt)}>{total}</span>{' '}
          <span className={s.countUnit}>{t.countUnit}</span>
        </p>
      </div>
      <WeekDots days={week} label={t.weekLabel(days)} count={<span aria-hidden="true">{t.thisWeek}</span>} />
      <HabitList habits={habits} label={t.habitsLabel(identity.statement)} brief />
      <PlanRows plans={plans} />
      <div>
        <Button variant="text" onClick={onAddHabit}>
          <Icon name="plus" size={18} />
          {t.addHabit}
        </Button>
      </div>
    </section>
  );
}

/** "Bớt: {label}" items, each opening its plan sheet. Mực and Chì only: the plan sits on an observed
 *  entry, so nothing here reads as something added (SPEC §13.1 color rule). Nothing for no plans. */
function PlanRows({ plans }: { plans: readonly PlanSummary[] }) {
  const t = vi.identities;
  const { go } = useNav();
  if (plans.length === 0) return null;
  return (
    <PageItems>
      {plans.map((p) => (
        <PageItem
          key={p.plan.id}
          href={paths.breakPlan(p.plan.id)}
          icon="shield"
          title={t.planRow(p.entry.label)}
          sub={t.planSub(p.total)}
          onOpen={() => go(paths.breakPlan(p.plan.id))}
        />
      ))}
    </PageItems>
  );
}

/** "Đang bớt": live plans that serve no active identity, after the identities. */
function PlansGroup({ plans }: { plans: readonly PlanSummary[] }) {
  const headingId = useId();
  return (
    <section className={s.plansGroup} aria-labelledby={headingId}>
      <SectionHeading id={headingId}>{vi.identities.plansHeading}</SectionHeading>
      <PlanRows plans={plans} />
    </section>
  );
}

/** "Đã cất": collapsed, archived identities with their totals; each opens its detail (Lấy lại). */
function ArchivedGroup({ archived }: { archived: readonly IdentitySummary[] }) {
  const t = vi.identities;
  const listId = useId();
  const [open, setOpen] = useState(false);

  return (
    <div>
      <h2 className={s.archivedHeading}>
        <button
          type="button"
          className={s.disclosure}
          aria-expanded={open}
          aria-controls={listId}
          onClick={() => setOpen((o) => !o)}
        >
          <span>{t.archivedGroup}</span>
          <span className={cx(s.caret, open && s.caretOpen)}>
            <Icon name="chevron" size={20} />
          </span>
        </button>
      </h2>
      <ul id={listId} className={s.archivedList} hidden={!open}>
        {archived.map((x) => (
          <li key={x.identity.id}>
            <AppLink to={paths.identity(x.identity.id)} className={s.archivedRow}>
              <span className={s.archivedText}>
                <span className={s.archivedStatement}>{t.statement(x.identity.statement)}</span>{' '}
                <span className={s.archivedTotal}>{t.total(x.total)}</span>
              </span>
              <span className={s.chevron}>
                <Icon name="chevron" size={20} />
              </span>
            </AppLink>
          </li>
        ))}
      </ul>
    </div>
  );
}
