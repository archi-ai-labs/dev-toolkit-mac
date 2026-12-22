import type { EntryIcon } from '../../domain/activityIcon';
import { ActivityGlyph } from '../../ui/activityIcons';

/** A habit's own drawing, or a plain dot while nothing fits its name. */
export function HabitGlyph({ name }: { name: EntryIcon }) {
  if (name !== 'dot') return <ActivityGlyph name={name} size={18} />;
  return (
    <svg width="18" height="18" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <circle cx="12" cy="12" r="4" fill="currentColor" />
    </svg>
  );
}
