import { useState } from 'react';
import { paths, useNav } from '../../app/routes';
import { vi } from '../../copy/vi';
import { validateBreakStep } from '../../domain/breakDraft';
import { sameText } from '../../domain/text';
import type { BreakDraft, PlanTaskLever } from '../../domain/types';
import { patchBreakDraft, useBreakDraftStore } from '../../store/breakDraftStore';
import { Button } from '../../ui/Button';
import { Screen } from '../../ui/Layout';
import type { BreakStepFrame } from './BreakWizard';
import { hasText, suggestionsFor } from './guards';
import { LeverTaskFields, type TaskRowModel } from './LeverTaskFields';
import s from './wizard.module.css';

const LEVERS: readonly PlanTaskLever[] = ['hide', 'block'];
type Lists = Pick<BreakDraft, 'hide' | 'block'>;
type PerLever<T> = Record<PlanTaskLever, T>;

/** Adds `text` to one list, trimmed; ignored when empty or already in either list (sameText). */
function addTask(lists: Lists, lever: PlanTaskLever, text: string): Lists {
  const clean = text.trim();
  if (clean === '' || hasText([...lists.hide, ...lists.block], clean)) return lists;
  return { ...lists, [lever]: [...lists[lever], clean] };
}

/** BW-levers: one-time changes that hide the cue or add a step in the way. SPEC §13.4 BW-levers. */
export function StepLevers({ frame }: { frame: BreakStepFrame }) {
  const { draft, entry } = frame;
  const t = vi.breakPlan.levers;
  const { go } = useNav();
  const suggestions: PerLever<readonly string[]> = {
    hide: suggestionsFor('hide', entry.label),
    block: suggestionsFor('block', entry.label),
  };

  // Texts written here stay listed (unticked) after an untick, so a tap brings them back.
  const [own, setOwn] = useState<PerLever<string[]>>(() => ({
    hide: draft.hide.filter((x) => !hasText(suggestions.hide, x)),
    block: draft.block.filter((x) => !hasText(suggestions.block, x)),
  }));
  const [writing, setWriting] = useState<PerLever<string | null>>({ hide: null, block: null });

  const latestLists = (): Lists => {
    const d = useBreakDraftStore.getState().draft ?? draft;
    return { hide: d.hide, block: d.block };
  };

  /** A suggestion typed by hand ticks that suggestion instead of adding a copy. */
  const asTyped = (lever: PlanTaskLever, text: string) => suggestions[lever].find((x) => sameText(x, text)) ?? text.trim();

  const toggle = (lever: PlanTaskLever, text: string, on: boolean) => {
    const lists = latestLists();
    if (on) patchBreakDraft(addTask(lists, lever, text));
    else patchBreakDraft({ ...lists, [lever]: lists[lever].filter((x) => !sameText(x, text)) });
  };

  const add = (lever: PlanTaskLever, typed: string) => {
    const text = asTyped(lever, typed);
    const lists = latestLists();
    const next = addTask(lists, lever, text);
    if (next === lists) return;
    patchBreakDraft(next);
    if (!hasText(suggestions[lever], text) && !hasText(own[lever], text)) {
      setOwn((o) => ({ ...o, [lever]: [...o[lever], text] }));
    }
  };

  /** What Tiếp commits: the lists plus any text still in an open input. */
  const withTyped = (lists: Lists): Lists =>
    LEVERS.reduce((acc, lever) => {
      const w = writing[lever];
      return w && w.trim() !== '' ? addTask(acc, lever, asTyped(lever, w)) : acc;
    }, lists);

  const missing = validateBreakStep('levers', { ...draft, ...withTyped(draft) }).missing ? t.missing : null;

  /** Tiếp and the why link keep what is still typed in an open input, as a chosen task. */
  const commitTyped = () => {
    const lists = latestLists();
    const next = withTyped(lists);
    if (next !== lists) patchBreakDraft(next);
  };

  const onNext = () => {
    commitTyped();
    frame.next();
  };

  const rows = (lever: PlanTaskLever): TaskRowModel[] =>
    [...suggestions[lever], ...own[lever]].map((text, i) => ({
      key: `${i < suggestions[lever].length ? 's' : 'o'}:${text}`,
      text,
      checked: hasText(draft[lever], text),
      onToggle: (on) => toggle(lever, text, on),
    }));

  return (
    <Screen
      title={t.title}
      titleSize="question"
      focusTitle
      header={frame.header}
      lead={vi.breakPlan.lead(entry.label)}
      footer={
        <Button missing={missing} onClick={onNext}>
          {vi.breakPlan.next}
        </Button>
      }
    >
      <p className={s.sub}>{t.sub}</p>
      <div className={s.sections}>
        {LEVERS.map((lever) => (
          <LeverTaskFields
            key={lever}
            lever={lever}
            heading
            rows={rows(lever)}
            writing={writing[lever]}
            onWriting={(text) => setWriting((w) => ({ ...w, [lever]: text }))}
            onAdd={(text) => add(lever, text)}
            note={lever === 'block' ? t.blockNote : undefined}
          />
        ))}
        <div>
          <Button
            variant="text"
            onClick={() => {
              // The card unmounts this step, and the open input's text lives only in its state; on the
              // way back it is a ticked row of its own, rebuilt from the draft.
              commitTyped();
              go(paths.aboutCard('bot'));
            }}
          >
            {t.why}
          </Button>
        </div>
      </div>
    </Screen>
  );
}
