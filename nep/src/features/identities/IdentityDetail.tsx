import { useEffect, useRef, useState } from 'react';
import { Redirect } from 'wouter';
import { paths, useNav } from '../../app/routes';
import { vi } from '../../copy/vi';
import { archiveIdentity, restoreIdentity, upsertIdentity } from '../../domain/commands';
import { isDomainError } from '../../domain/errors';
import type { IdentitySummary } from '../../domain/types';
import { apply } from '../../store/appStore';
import { useIdentitySummaries } from '../../store/selectors';
import { showToast } from '../../store/uiStore';
import { Button } from '../../ui/Button';
import { Screen, SectionHeading, StepHeader } from '../../ui/Layout';
import { Dialog } from '../../ui/Overlay';
import { useStartHabit } from '../wizard/start';
import { HabitList } from './HabitList';
import s from './IdentityDetail.module.css';
import { StatementEditor, type StatementValue } from './StatementEditor';

/** T2a Identity detail (#/identities/:id). SPEC §4 T2a. Unknown id -> /identities. */
export function IdentityDetail({ id }: { id: string }) {
  const summary = useIdentitySummaries().find((x) => x.identity.id === id);
  if (!summary) return <Redirect to={paths.identities} replace />;
  return <DetailView key={id} summary={summary} />;
}

function DetailView({ summary }: { summary: IdentitySummary }) {
  const t = vi.identities;
  const d = t.detail;
  const nav = useNav();
  const startHabit = useStartHabit();
  const { identity, habits, total } = summary;
  const archived = identity.archivedAt !== undefined;
  const [dialogOpen, setDialogOpen] = useState(false);

  // Cất đi and Lấy lại replace each other; the one that appears takes focus.
  const lifecycleArea = useRef<HTMLDivElement>(null);
  const focusLifecycle = useRef(false);
  useEffect(() => {
    if (!focusLifecycle.current) return;
    focusLifecycle.current = false;
    lifecycleArea.current?.querySelector('button')?.focus();
  }, [archived]);

  const save = ({ statement, desiredOutcome }: StatementValue) => {
    apply(upsertIdentity, { id: identity.id, statement, desiredOutcome });
    showToast({ text: d.saved });
  };

  const archive = () => {
    try {
      apply(archiveIdentity, { id: identity.id });
    } catch (e) {
      // A habit was added for this person meanwhile; the dialog now explains why not.
      if (isDomainError(e, 'INVALID_INPUT')) return;
      throw e;
    }
    focusLifecycle.current = true;
    setDialogOpen(false);
    showToast({ text: d.archived });
  };

  const restore = () => {
    apply(restoreIdentity, { id: identity.id });
    focusLifecycle.current = true;
    showToast({ text: d.restored });
  };

  // archiveIdentity refuses while any non-retired habit (active or paused) remains.
  const blocking = habits.length;
  const closeDialog = () => setDialogOpen(false);

  return (
    <Screen
      title={t.statement(identity.statement)}
      titleSize="question"
      // The title takes focus when the person opens, not when a save renames them mid-edit.
      focusTitle
      focusKey={identity.id}
      lead={t.total(total)}
      header={<StepHeader onBack={() => nav.back(paths.identities)} />}
    >
      {archived ? (
        <p className={s.note}>{d.archivedNote}</p>
      ) : (
        <>
          <StatementEditor
            initialStatement={identity.statement}
            outcome={identity.desiredOutcome ?? ''}
            submitLabel={vi.common.save}
            onSubmit={save}
          />

          <SectionHeading>{d.habitsHeading}</SectionHeading>
          {habits.length === 0 && <p className={s.note}>{d.noHabits}</p>}
          <HabitList habits={habits} label={t.habitsLabel(identity.statement)} />
          <div className={s.addHabit}>
            <Button variant="secondary" onClick={() => startHabit({ identity: { existingId: identity.id } })}>
              {t.addHabit}
            </Button>
          </div>
        </>
      )}

      <div ref={lifecycleArea} className={s.lifecycle}>
        {archived ? (
          <Button variant="secondary" onClick={restore}>
            {d.restore}
          </Button>
        ) : (
          <Button variant="text" onClick={() => setDialogOpen(true)}>
            {d.archive}
          </Button>
        )}
      </div>

      <Dialog
        open={dialogOpen && !archived}
        title={blocking > 0 ? d.archiveBlockedTitle(blocking) : d.archiveTitle}
        body={blocking > 0 ? d.archiveBlockedBody : d.archiveBody}
        onClose={closeDialog}
        actions={
          blocking > 0
            ? [{ label: vi.common.understood, onClick: closeDialog }]
            : [
                { label: d.archive, onClick: archive },
                { label: vi.common.cancel, onClick: closeDialog },
              ]
        }
      />
    </Screen>
  );
}
