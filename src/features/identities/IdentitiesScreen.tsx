import { useEffect, useId, useMemo, useRef, useState } from 'react';
import { paths, useNav } from '../../app/routes';
import { vi } from '../../copy/vi';
import { upsertIdentity } from '../../domain/commands';
import { sameText } from '../../domain/text';
import type { Id, IdentitySummary, VoteStroke } from '../../domain/types';
import { voteStrokes } from '../../domain/votes';
import { apply } from '../../store/appStore';
import { useData, useIdentitySummaries, usePlanSummaries, useToday, type PlanSummary } from '../../store/selectors';
import { Button } from '../../ui/Button';
import { cx } from '../../ui/cx';
import { Icon } from '../../ui/Icon';
import { RowButton, Screen, SectionHeading } from '../../ui/Layout';
import { Tally } from '../../ui/Tally';
import { useStartHabit } from '../wizard/start';
import { AppLink } from './AppLink';
import { HabitList } from './HabitList';
import s from './IdentitiesScreen.module.css';
import { ReflectSection, ReflectTopRow } from './ReflectSection';
import { StatementEditor, type StatementValue } from './StatementEditor';

/** T2 Bạn đang trở thành (#/identities). SPEC §4 T2, with the v1.2 reflection rows (§14.4 T2). */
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

  // All-time strokes per identity; the field shows the newest that fit.
  const strokes = useMemo(() => {
    const out = new Map<Id, VoteStroke[]>();
    for (const x of summaries) {
      if (!x.identity.archivedAt) out.set(x.identity.id, voteStrokes(data, { identityId: x.identity.id }, today));
    }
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
    // The lead points at the strokes "bên dưới", so with none to point at it keeps only what a phiếu is.
    <Screen title={t.title} lead={active.length > 0 ? t.lead : t.leadNoStrokes}>
      <AppLink to={paths.aboutCard('phieu')} className={s.why}>
        {t.why}
      </AppLink>

      <ReflectTopRow />

      {active.map((x) => (
        <IdentitySection
          key={x.identity.id}
          summary={x}
          strokes={strokes.get(x.identity.id) ?? []}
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
            {t.addIdentity}
          </Button>
        )}
      </div>

      {unfiled.length > 0 && <PlansGroup plans={unfiled} />}

      <ReflectSection />

      {archived.length > 0 && <ArchivedGroup archived={archived} />}
    </Screen>
  );
}

interface IdentitySectionProps {
  summary: IdentitySummary;
  strokes: readonly VoteStroke[];
  plans: readonly PlanSummary[];
  linkRef: (el: HTMLAnchorElement | null) => void;
  onAddHabit: () => void;
}

function IdentitySection({ summary, strokes, plans, linkRef, onAddHabit }: IdentitySectionProps) {
  const t = vi.identities;
  const headingId = useId();
  const { identity, habits, total, p7, p30 } = summary;

  return (
    <section className={s.identity} aria-labelledby={headingId}>
      <h2 id={headingId} className={s.statement}>
        <AppLink ref={linkRef} to={paths.identity(identity.id)} className={s.statementLink}>
          <span className={s.statementText}>{t.statement(identity.statement)}</span>
          <span className={s.chevron}>
            <Icon name="chevron" />
          </span>
        </AppLink>
      </h2>
      <Tally
        strokes={strokes}
        size="field"
        label={t.tallyLabel(total, identity.statement)}
        hiddenLabel={(n) => t.hiddenVotes(n)}
      />
      <div className={s.counts}>
        <p className={s.total}>{t.total(total)}</p>
        <p className={s.pace}>{t.pace(p7, p30)}</p>
      </div>
      <HabitList habits={habits} label={t.habitsLabel(identity.statement)} />
      <PlanRows plans={plans} />
      <div className={s.addHabit}>
        <Button variant="secondary" onClick={onAddHabit}>
          {t.addHabit}
        </Button>
      </div>
    </section>
  );
}

/** "Bớt: {label}" rows, each opening its plan sheet. Mực and Chì only: the plan sits on an observed
 *  entry, so nothing here reads as something added (SPEC §13.1 color rule). Nothing for no plans. */
function PlanRows({ plans }: { plans: readonly PlanSummary[] }) {
  const t = vi.identities;
  const { go } = useNav();
  if (plans.length === 0) return null;
  return (
    <ul className={s.plans}>
      {plans.map((p) => (
        <li key={p.plan.id}>
          <RowButton
            label={t.planRow(p.entry.label)}
            sub={t.planSub(p.total)}
            chevron
            onClick={() => go(paths.breakPlan(p.plan.id))}
          />
        </li>
      ))}
    </ul>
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
    <div className={s.archived}>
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
