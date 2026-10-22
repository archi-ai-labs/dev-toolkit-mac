import type { AppData, FourLaws, Id, ScorecardEntry } from '../../domain/types';

// A recurring prep line ("Làm việc chuẩn bị này sau: …") hangs off an entry of the day. Once that
// entry is deleted the line has nowhere to go: archiveEntry moves it, and updateHabit / draftToHabit
// turn a link that is still stale into a one-time task (domain dropStalePrep). These helpers keep the
// editors from showing or re-sending such a link.

/** The entry the prep hangs off, while it is still in the day. */
export function prepEntryOf(data: AppData, laws: FourLaws): ScorecardEntry | undefined {
  const id = laws.easy?.attachToEntryId;
  const entry = id ? data.entries[id] : undefined;
  return entry && !entry.archivedAt ? entry : undefined;
}

/** `laws` without an attachToEntryId that `isLive` rejects; the same object when nothing changes. */
export function withoutStalePrep(laws: FourLaws, isLive: (id: Id) => boolean): FourLaws {
  const easy = laws.easy;
  if (!easy?.attachToEntryId || isLive(easy.attachToEntryId)) return laws;
  return { ...laws, easy: { prep: easy.prep, ...(easy.taskId ? { taskId: easy.taskId } : {}) } };
}
