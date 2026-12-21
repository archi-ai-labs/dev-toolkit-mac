import { changeSchedule, reanchorHabit, updateEntry, updateHabit, type HabitPatch } from '../../domain/commands';
import { DomainError } from '../../domain/errors';
import { sameSchedule, scheduleOn } from '../../domain/schedule';
import type { Command, HabitDraft } from '../../domain/types';

/** The re-anchor step's Tiếp as one change (one save, one undo snapshot): reanchorHabit, then whatever
 *  else the step edits for that habit (place, time, the "Chỉ làm …" schedule) and the "Thường vội"
 *  flag on the new anchor entry. */
export const applyReanchorDraft: Command<{ draft: HabitDraft }> = (data, { draft }, ctx) => {
  const id = draft.reanchorHabitId;
  const h = id ? data.habits[id] : undefined;
  const anchor = draft.anchor;
  if (draft.mode !== 'reanchor' || !h || !anchor) throw new DomainError('DRAFT_INCOMPLETE', { mode: draft.mode });

  let next = reanchorHabit(data, { id: h.id, anchor }, ctx);

  const patch: HabitPatch = {};
  const location = draft.location?.trim();
  if (location && location !== h.location) patch.location = location;
  if (draft.timeMin !== h.timeMin) patch.timeMin = draft.timeMin;
  if (Object.keys(patch).length > 0) next = updateHabit(next, { id: h.id, patch }, ctx);

  if (draft.schedule && !sameSchedule(draft.schedule, scheduleOn(h, ctx.today))) {
    next = changeSchedule(next, { id: h.id, schedule: draft.schedule }, ctx);
  }
  if (draft.anchorRushed && anchor.type === 'entry') {
    next = updateEntry(next, { id: anchor.id, patch: { oftenRushed: true } }, ctx);
  }
  return next;
};
