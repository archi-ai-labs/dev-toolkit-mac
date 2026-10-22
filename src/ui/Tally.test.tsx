import { render, screen } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { describe, expect, it, vi as vitest } from 'vitest';
import type { CheckInKey, TodayState, VoteStroke } from '../domain/types';
import { CheckControl, Tally } from './Tally';

function strokes(n: number, habitId = 'h1'): VoteStroke[] {
  return Array.from({ length: n }, (_, i) => {
    const date = `2026-${String(Math.floor(i / 28) + 1).padStart(2, '0')}-${String((i % 28) + 1).padStart(2, '0')}`;
    return { key: `${habitId}|${date}` as CheckInKey, date };
  });
}

const strokePaths = (img: HTMLElement) => img.querySelectorAll('path');

describe('Tally', () => {
  it('is one labelled image with one path per stroke', () => {
    render(<Tally strokes={strokes(12)} size="strip" width={218} label="23 votes for a reader" />);
    const img = screen.getByRole('img', { name: '23 votes for a reader' });
    expect(img.tagName.toLowerCase()).toBe('svg');
    expect(strokePaths(img)).toHaveLength(12);
  });

  it('draws nothing for no strokes but keeps the label', () => {
    render(<Tally strokes={[]} size="block" width={300} label="0 votes" />);
    expect(strokePaths(screen.getByRole('img', { name: '0 votes' }))).toHaveLength(0);
  });

  it('keeps the strip to one line: the newest whole groups that fit', () => {
    // 218px strip: 9 groups of 5 (SPEC §8.12).
    render(<Tally strokes={strokes(47)} size="strip" width={218} label="strip" />);
    const img = screen.getByRole('img', { name: 'strip' });
    // 10 groups (9 full + 2 strokes); the oldest whole group is left out.
    expect(strokePaths(img)).toHaveLength(42);
    expect(Number(img.getAttribute('height'))).toBe(24);
  });

  it('reports the strokes left out of a full field', () => {
    // 64px field: 2 groups per row, 8 rows = 80 strokes.
    render(
      <Tally
        strokes={strokes(83)}
        size="field"
        width={64}
        label="83 votes"
        hiddenLabel={(n) => `and ${n} earlier`}
      />,
    );
    expect(strokePaths(screen.getByRole('img', { name: '83 votes' }))).toHaveLength(78);
    expect(screen.getByText('and 5 earlier')).toBeInTheDocument();
  });

  it('animates only the stroke named by drawKey', () => {
    const list = strokes(7);
    const newest = list[6]?.key;
    render(<Tally strokes={list} size="strip" width={218} label="strip" drawKey={newest} />);
    const drawing = screen.getByRole('img', { name: 'strip' }).querySelectorAll('[data-drawing]');
    expect(drawing).toHaveLength(1);
    expect(drawing[0]).toHaveAttribute('pathLength', '1');
  });

  it('draws the same strokes for the same keys', () => {
    const { container: a } = render(<Tally strokes={strokes(9)} size="block" width={240} label="a" />);
    const { container: b } = render(<Tally strokes={strokes(9)} size="block" width={240} label="b" />);
    const ds = (c: HTMLElement) => [...c.querySelectorAll('path')].map((p) => p.getAttribute('d'));
    expect(ds(a)).toEqual(ds(b));
  });
});

describe('CheckControl', () => {
  const states: (TodayState | 'pendingAfterMiss')[] = [
    'pending',
    'pendingAfterMiss',
    'done',
    'skipped',
    'notScheduled',
    'beforeStart',
    'paused',
  ];

  it.each(states.filter((s) => s !== 'paused'))('%s: aria-pressed is true only when done', (state) => {
    render(<CheckControl state={state} label="Done: open the book" onPress={() => {}} />);
    const button = screen.getByRole('button', { name: 'Done: open the book' });
    expect(button).toHaveAttribute('aria-pressed', state === 'done' ? 'true' : 'false');
    expect(button).toHaveAttribute('data-state', state);
  });

  it('paused: a plain button, not a toggle, since its tap opens the habit sheet', () => {
    render(<CheckControl state="paused" label="Done: open the book" onPress={() => {}} />);
    const button = screen.getByRole('button', { name: 'Done: open the book' });
    expect(button).not.toHaveAttribute('aria-pressed');
    expect(button).toHaveAttribute('data-state', 'paused');
  });

  it('says each state in words through its description, so the shape is not the only cue', () => {
    for (const state of states) {
      const { unmount } = render(
        <CheckControl state={state} label="Done: open the book" stateLabel={`state ${state}`} onPress={() => {}} />,
      );
      // The name stays "Đã làm: …" (SPEC §4 T1); the state is the description.
      const button = screen.getByRole('button', { name: 'Done: open the book' });
      expect(button).toHaveAccessibleDescription(`state ${state}`);
      unmount();
    }
  });

  it('has no description when no stateLabel is given', () => {
    render(<CheckControl state="pending" label="Done: open the book" onPress={() => {}} />);
    expect(screen.getByRole('button', { name: 'Done: open the book' })).not.toHaveAttribute('aria-describedby');
  });

  it('gives every state its own shape', () => {
    const shapes = states.map((state) => {
      const { container, unmount } = render(<CheckControl state={state} label={state} onPress={() => {}} />);
      const svg = container.querySelector('svg');
      // Disc and tick are always present (for the fill transition); the rest is the shape.
      const parts = [...(svg?.children ?? [])]
        .slice(2)
        .map((el) => `${el.tagName}:${el.getAttribute('r') ?? ''}:${el.getAttribute('stroke-dasharray') ?? ''}`)
        .join('|');
      unmount();
      return `${state === 'done' ? 'filled' : 'hollow'}/${parts}`;
    });
    expect(new Set(shapes).size).toBe(states.length);
  });

  it('calls onPress on tap', async () => {
    const user = userEvent.setup();
    const onPress = vitest.fn();
    render(<CheckControl state="notScheduled" label="Bonus" onPress={onPress} />);
    await user.click(screen.getByRole('button', { name: 'Bonus' }));
    expect(onPress).toHaveBeenCalledTimes(1);
  });
});
