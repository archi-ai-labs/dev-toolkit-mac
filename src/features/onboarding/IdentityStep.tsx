import { useEffect, useId, useRef, useState } from 'react';
import { vi } from '../../copy/vi';
import { archiveIdentity, upsertIdentity } from '../../domain/commands';
import { looksLikeOutcome } from '../../domain/text';
import type { Id } from '../../domain/types';
import { apply, useAppStore } from '../../store/appStore';
import { Button } from '../../ui/Button';
import { ChipRow, Field, TextInput } from '../../ui/Field';
import { Screen, StepHeader } from '../../ui/Layout';
import { DreamArt } from './art';
import { useStepTo } from './flow';
import s from './IdentityStep.module.css';

const MAX_STATEMENTS = 3;

/** While nothing is written, each chip lights up as the drawing dreams of it. */
const CUES = [s.cue0, s.cue1, s.cue2, s.cue3, s.cue4, s.cue5];

interface Row {
  key: number;
  /** Set when the row edits an identity saved on an earlier pass (the user came back from O4). */
  id?: Id;
  statement: string;
}

interface Initial {
  rows: Row[];
  outcome: string;
}

let nextRowKey = 1;

function initialState(): Initial {
  const saved = Object.values(useAppStore.getState().data.identities)
    .filter((i) => !i.archivedAt)
    .sort((a, b) => a.order - b.order)
    .slice(0, MAX_STATEMENTS);
  if (saved.length === 0) return { rows: [{ key: nextRowKey++, statement: '' }], outcome: '' };
  return {
    rows: saved.map((i) => ({ key: nextRowKey++, id: i.id, statement: i.statement })),
    outcome: saved[0]?.desiredOutcome ?? '',
  };
}

// People often type the whole sentence; the prefix is already on screen.
const prefixPattern = new RegExp(`^${vi.common.identityPrefix}\\s+`, 'iu');
const cleanStatement = (raw: string) => raw.normalize('NFC').trim().replace(prefixPattern, '').trim();

/** O3 (#/onboarding/identity). SPEC §4 O3. */
export function IdentityStep() {
  const t = vi.onboarding.identity;
  const stepTo = useStepTo();
  const baseId = useId();
  const [initial] = useState(initialState);
  const [rows, setRows] = useState<Row[]>(initial.rows);
  const [outcome, setOutcome] = useState(initial.outcome);
  const [outcomeOpen, setOutcomeOpen] = useState(initial.outcome !== '');
  /** The chips fill the statement field the user last touched. */
  const [activeKey, setActiveKey] = useState<number>(() => initial.rows[0]?.key ?? 0);
  /** Row whose statement currently shows the outcome warning (at most one). */
  const [warningKey, setWarningKey] = useState<number | null>(null);
  /** "Giữ câu này" answers as `${rowKey}|${statement}`, so the same text never warns twice. */
  const [kept, setKept] = useState<ReadonlySet<string>>(() => new Set());
  const inputs = useRef(new Map<number, HTMLInputElement>());
  const focusAfterRender = useRef<number | null>(null);
  const outcomeRef = useRef<HTMLInputElement>(null);
  const focusOutcome = useRef(false);

  useEffect(() => {
    if (focusAfterRender.current === null) return;
    inputs.current.get(focusAfterRender.current)?.focus();
    focusAfterRender.current = null;
  }, [rows]);

  // The link that opened the outcome field is gone; the field takes its place and the focus.
  useEffect(() => {
    if (!outcomeOpen || !focusOutcome.current) return;
    focusOutcome.current = false;
    outcomeRef.current?.focus();
  }, [outcomeOpen]);

  const filled = rows.filter((r) => cleanStatement(r.statement) !== '');

  const needsWarning = (r: Row) => {
    const text = cleanStatement(r.statement);
    return text !== '' && looksLikeOutcome(text) && !kept.has(`${r.key}|${text}`);
  };

  const setStatement = (key: number, statement: string) => {
    setRows((rs) => rs.map((r) => (r.key === key ? { ...r, statement } : r)));
    if (warningKey === key) setWarningKey(null);
  };

  const addRow = () => {
    const key = nextRowKey++;
    focusAfterRender.current = key;
    setRows((rs) => [...rs, { key, statement: '' }]);
    setActiveKey(key);
  };

  const rewrite = (key: number) => {
    setWarningKey(null);
    const input = inputs.current.get(key);
    input?.focus();
    input?.select();
  };

  const keepStatement = (r: Row) => {
    setKept((k) => new Set(k).add(`${r.key}|${cleanStatement(r.statement)}`));
    setWarningKey(null);
    // The warning's buttons go with it: focus returns to the statement it was about.
    inputs.current.get(r.key)?.focus();
  };

  const next = () => {
    const offending = filled.find(needsWarning);
    if (offending) {
      setWarningKey(offending.key);
      inputs.current.get(offending.key)?.focus();
      return;
    }
    const outcomeOwner = filled[0]?.key;
    for (const r of rows) {
      const statement = cleanStatement(r.statement);
      if (statement) {
        // The single outcome field belongs to the first statement; '' clears an outcome saved before,
        // undefined leaves the other identities' outcomes alone.
        const desiredOutcome = r.key === outcomeOwner ? outcome.trim() : undefined;
        apply(upsertIdentity, { id: r.id, statement, desiredOutcome });
      } else if (r.id) {
        // A statement saved on an earlier pass was cleared. Nothing can hang off it yet.
        apply(archiveIdentity, { id: r.id });
      }
    }
    stepTo('rate');
  };

  const activeStatement = cleanStatement(rows.find((r) => r.key === activeKey)?.statement ?? '');
  // The drawing dreams of every chip in turn until something is written, then of the chip it matches,
  // or of a sparkle for words of the user's own.
  const chipIndex = (t.chips as readonly string[]).indexOf(activeStatement);
  const dream = activeStatement === '' ? undefined : chipIndex >= 0 ? chipIndex : ('own' as const);

  // Để sau sits in the header, as on the rating step, so the screen fits a phone without scrolling.
  const header = (
    <StepHeader
      step={2}
      total={3}
      numbered
      onBack={() => stepTo('list')}
      right={{ label: vi.common.later, onClick: () => stepTo('rate') }}
    />
  );

  const footer = (
    <Button variant="primary" missing={filled.length === 0 ? t.missing : null} onClick={next}>
      {vi.common.next}
    </Button>
  );

  return (
    <Screen
      title={t.title}
      titleSize="question"
      focusTitle
      header={header}
      art={<DreamArt dream={dream} />}
      lead={t.body}
      footer={footer}
    >

      <div className={s.statements}>
        {rows.map((r, i) => {
          const warningId = `${baseId}-warning-${r.key}`;
          const showWarning = warningKey === r.key;
          return (
            <div key={r.key} className={s.statement}>
              <Field label={t.statementLabel(i + 1)} hideLabel>
                {(c) => (
                  <TextInput
                    {...c}
                    ref={(el) => {
                      if (el) inputs.current.set(r.key, el);
                      else inputs.current.delete(r.key);
                    }}
                    aria-describedby={
                      [c['aria-describedby'], showWarning ? warningId : undefined].filter(Boolean).join(' ') ||
                      undefined
                    }
                    prefix={vi.common.identityPrefix}
                    placeholder={t.placeholder}
                    value={r.statement}
                    autoComplete="off"
                    autoCapitalize="none"
                    onFocus={() => setActiveKey(r.key)}
                    onChange={(e) => setStatement(r.key, e.target.value)}
                    onBlur={() => {
                      if (needsWarning(r)) setWarningKey(r.key);
                    }}
                  />
                )}
              </Field>

              {/* Always mounted, so the warning is announced when it appears. */}
              <div className={showWarning ? s.warning : undefined}>
                <div aria-live="polite">
                  {showWarning && (
                    <p id={warningId} className={s.warningText}>
                      {t.outcomeWarning}
                    </p>
                  )}
                </div>
                {showWarning && (
                  <div className={s.inline}>
                    <Button variant="text" onClick={() => rewrite(r.key)}>
                      {vi.common.rewrite}
                    </Button>
                    <Button variant="text" onClick={() => keepStatement(r)}>
                      {t.keepStatement}
                    </Button>
                  </div>
                )}
              </div>
            </div>
          );
        })}
      </div>

      <div className={s.chips}>
        <ChipRow
          chips={t.chips.map((chip, i) => ({
            key: chip,
            label: chip,
            selected: chip === activeStatement,
            className: dream === undefined ? CUES[i] : undefined,
          }))}
          onPick={(chip) => setStatement(activeKey, chip)}
        />
      </div>

      <div className={s.more}>
        {outcomeOpen && (
          <Field label={t.outcomeLabel}>
            {(c) => (
              <TextInput
                {...c}
                ref={outcomeRef}
                placeholder={t.outcomePlaceholder}
                value={outcome}
                autoComplete="off"
                autoCapitalize="none"
                onChange={(e) => setOutcome(e.target.value)}
              />
            )}
          </Field>
        )}
        {/* The two optional extras share one row. */}
        <div className={s.moreLinks}>
          {rows.length < MAX_STATEMENTS && (
            <Button variant="text" onClick={addRow}>
              {t.addAnother}
            </Button>
          )}
          {!outcomeOpen && (
            <Button
              variant="text"
              aria-expanded={false}
              onClick={() => {
                focusOutcome.current = true;
                setOutcomeOpen(true);
              }}
            >
              {t.addOutcome}
            </Button>
          )}
        </div>
      </div>
    </Screen>
  );
}
