import { useEffect, useId, useRef, useState } from 'react';
import { vi } from '../../copy/vi';
import { archiveIdentity, upsertIdentity } from '../../domain/commands';
import { foldVi, looksLikeOutcome } from '../../domain/text';
import type { Id } from '../../domain/types';
import { apply, useAppStore } from '../../store/appStore';
import { Button } from '../../ui/Button';
import { cx } from '../../ui/cx';
import { ChipRow, Field, TextInput } from '../../ui/Field';
import { Screen, StepHeader } from '../../ui/Layout';
import { DreamArt, DreamMark, type Dream } from './art';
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

function initialState(): Initial {
  const saved = Object.values(useAppStore.getState().data.identities)
    .filter((i) => !i.archivedAt)
    .sort((a, b) => a.order - b.order)
    .slice(0, MAX_STATEMENTS);
  if (saved.length === 0) return { rows: [{ key: 1, statement: '' }], outcome: '' };
  return {
    rows: saved.map((i, n) => ({ key: n + 1, id: i.id, statement: i.statement })),
    outcome: saved[0]?.desiredOutcome ?? '',
  };
}

// People often type the whole sentence; the prefix is already on screen.
const prefixPattern = new RegExp(`^${vi.common.identityPrefix}\\s+`, 'iu');
const cleanStatement = (raw: string) => raw.normalize('NFC').trim().replace(prefixPattern, '').trim();

const CHIPS: readonly string[] = vi.onboarding.identity.chips;
/** A statement and a chip are the same when they read the same without accents or case. */
const sameAs = (a: string, b: string) => foldVi(a) === foldVi(b);
/** The chip a statement matches (its index), or 'own'; nothing for an empty one. */
function dreamFor(statement: string): Dream | undefined {
  if (statement === '') return undefined;
  const at = CHIPS.findIndex((c) => sameAs(c, statement));
  return at >= 0 ? at : 'own';
}

/** O3 (#/onboarding/identity). SPEC §4 O3. */
export function IdentityStep() {
  const t = vi.onboarding.identity;
  const stepTo = useStepTo();
  const baseId = useId();
  const [initial] = useState(initialState);
  const [rows, setRows] = useState<Row[]>(initial.rows);
  // Row keys count up per mount. A ref rather than a module counter: a hot reload re-runs the module
  // but keeps the rows, and a counter back at 1 would hand a new row the key of an old one.
  const lastKey = useRef(initial.rows.length);
  const [outcome, setOutcome] = useState(initial.outcome);
  const [outcomeOpen, setOutcomeOpen] = useState(initial.outcome !== '');
  /** Saved identities whose rows a chip took away; archived on Tiếp, like a statement cleared by hand. */
  const [dropped, setDropped] = useState<readonly Id[]>([]);
  /** A chip was tapped with three statements written. */
  const [full, setFull] = useState(false);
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
    setFull(false);
  };

  const addRow = () => {
    const key = ++lastKey.current;
    focusAfterRender.current = key;
    setRows((rs) => [...rs, { key, statement: '' }]);
  };

  /** A lit chip takes its statement away: the row goes, or is emptied when it is the only one. */
  const dropRow = (r: Row) => {
    setFull(false);
    if (warningKey === r.key) setWarningKey(null);
    if (rows.length === 1) {
      setStatement(r.key, '');
      return;
    }
    setRows((rs) => rs.filter((x) => x.key !== r.key));
    const id = r.id;
    if (id) setDropped((d) => [...d, id]);
  };

  // Each lit chip is one statement. An unlit one fills the first empty field, or adds a field.
  const pickChip = (chip: string) => {
    const lit = rows.find((r) => sameAs(cleanStatement(r.statement), chip));
    if (lit) {
      dropRow(lit);
      return;
    }
    const empty = rows.find((r) => cleanStatement(r.statement) === '');
    if (empty) setStatement(empty.key, chip);
    else if (rows.length < MAX_STATEMENTS) {
      const key = ++lastKey.current;
      setRows((rs) => [...rs, { key, statement: chip }]);
    } else setFull(true);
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

  /** Writes what is on screen: each statement upserted, a cleared or dropped saved one archived. */
  const save = () => {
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
    for (const id of dropped) apply(archiveIdentity, { id });
  };

  const next = () => {
    const offending = filled.find(needsWarning);
    if (offending) {
      setWarningKey(offending.key);
      inputs.current.get(offending.key)?.focus();
      return;
    }
    save();
    stepTo('rate');
  };

  // Quay lại keeps what was typed: the step reopens from the saved identities. The outcome warning
  // waits for Tiếp.
  const back = () => {
    save();
    stepTo('list');
  };

  // The drawing dreams of every chip in turn until something is written, then of each statement: the
  // chip it matches, or a sparkle for words of the user's own. Each field ends in its own dream.
  const dreamOfRow = new Map(rows.map((r) => [r.key, dreamFor(cleanStatement(r.statement))]));
  const dreams = rows.flatMap((r) => {
    const dream = dreamOfRow.get(r.key);
    return dream === undefined ? [] : [{ key: r.key, dream }];
  });
  const isLit = (chip: string) => rows.some((r) => sameAs(cleanStatement(r.statement), chip));

  // Để sau sits in the header, as on the rating step, so the screen fits a phone without scrolling.
  const header = (
    <StepHeader
      step={2}
      total={3}
      numbered
      onBack={back}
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
      art={
        <DreamArt
          dreams={dreams}
          className={cx(
            s.dream,
            rows.length === 2 && s.rows2,
            rows.length >= 3 && s.rows3,
            outcomeOpen && s.withOutcome,
          )}
        />
      }
      lead={t.body}
      footer={footer}
    >

      <div className={s.statements}>
        {rows.map((r, i) => {
          const warningId = `${baseId}-warning-${r.key}`;
          const showWarning = warningKey === r.key;
          const dream = dreamOfRow.get(r.key);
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
                    suffix={dream !== undefined && <DreamMark key={String(dream)} dream={dream} className={s.mark} />}
                    placeholder={t.placeholder}
                    value={r.statement}
                    autoComplete="off"
                    autoCapitalize="none"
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
            selected: isLit(chip),
            className: dreams.length === 0 ? CUES[i] : undefined,
          }))}
          onPick={pickChip}
        />
        <p className={s.full} aria-live="polite">
          {full ? t.full : ''}
        </p>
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
