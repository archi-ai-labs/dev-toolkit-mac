import { createRef } from 'react';
import { render, screen } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { describe, expect, it, vi as vitest } from 'vitest';
import type { CheckInKey, TallyStroke, TodayState, VoteStroke } from '../domain/types';
import { AvoidControl, CheckControl, Tally } from './Tally';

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

/** Avoidances of a break plan: key `${planId}|${at}`, several on one day. */
function avoided(n: number, planId = 'p1'): TallyStroke[] {
  return Array.from({ length: n }, (_, i) => {
    const day = String(Math.floor(i / 3) + 1).padStart(2, '0');
    return { key: `${planId}|2026-10-${day}T0${i % 3}:00:00.000Z`, date: `2026-10-${day}` };
  });
}

describe('Tally ink="pencil" (hollow strokes, SPEC §13.5)', () => {
  const layers = (img: HTMLElement) => ({
    outer: img.querySelector('g[data-layer="outer"]'),
    inner: img.querySelector('g[data-layer="inner"]'),
  });

  it('draws every outline first, then every core, from the same paths', () => {
    render(<Tally ink="pencil" strokes={avoided(12)} size="strip" width={218} label="12 avoided" />);
    const img = screen.getByRole('img', { name: '12 avoided' });
    const { outer, inner } = layers(img);
    // Two groups in this order, and nothing drawn outside them.
    expect([...img.children].map((el) => el.getAttribute('data-layer'))).toEqual(['outer', 'inner']);
    const ds = (g: Element | null) => [...(g?.querySelectorAll('path') ?? [])].map((p) => p.getAttribute('d'));
    expect(ds(outer)).toHaveLength(12);
    expect(ds(inner)).toEqual(ds(outer));
  });

  it('uses the vote stroke shape: the same keys give the same paths as the violet tally', () => {
    const list = avoided(9);
    const { container: violet } = render(<Tally strokes={list} size="block" width={240} label="violet" />);
    const { container: pencil } = render(<Tally ink="pencil" strokes={list} size="block" width={240} label="pencil" />);
    const outer = pencil.querySelector('g[data-layer="outer"]');
    const ds = (root: Element | null) => [...(root?.querySelectorAll('path') ?? [])].map((p) => p.getAttribute('d'));
    expect(ds(outer)).toEqual(ds(violet));
  });

  it('has no ô-li grid; the violet tally keeps it', () => {
    const { container: pencil } = render(<Tally ink="pencil" strokes={avoided(3)} size="strip" width={218} label="p" />);
    const { container: violet } = render(<Tally strokes={avoided(3)} size="strip" width={218} label="v" />);
    const decorations = (c: HTMLElement) => c.querySelectorAll('[aria-hidden="true"]:not(svg)');
    expect(decorations(pencil)).toHaveLength(0);
    expect(decorations(violet)).toHaveLength(1);
  });

  it('animates the newest stroke in both groups, and only that one', () => {
    const list = avoided(7);
    const newest = list[6]?.key;
    render(<Tally ink="pencil" strokes={list} size="strip" width={218} label="strip" drawKey={newest} />);
    const img = screen.getByRole('img', { name: 'strip' });
    const { outer, inner } = layers(img);
    for (const g of [outer, inner]) {
      const drawing = g?.querySelectorAll('[data-drawing]') ?? [];
      expect(drawing).toHaveLength(1);
      expect(drawing[0]).toHaveAttribute('pathLength', '1');
      // The animated path is the last one, drawn above the older cores of its group.
      expect(g?.lastElementChild).toBe(drawing[0]);
    }
  });

  it('keeps the strip one 24px line and the count after the strokes', () => {
    render(
      <Tally
        ink="pencil"
        strokes={avoided(47)}
        size="strip"
        width={218}
        label="strip"
        count={<span>Đã tránh 47 lần</span>}
      />,
    );
    const img = screen.getByRole('img', { name: 'strip' });
    expect(Number(img.getAttribute('height'))).toBe(24);
    expect(img.nextElementSibling).toHaveTextContent('Đã tránh 47 lần');
  });

  it('keeps the label and draws nothing for no strokes', () => {
    render(<Tally ink="pencil" strokes={[]} size="block" width={300} label="0 avoided" />);
    expect(screen.getByRole('img', { name: '0 avoided' }).querySelectorAll('path')).toHaveLength(0);
  });

  it('leaves the violet rendering as it was: paths straight in the svg, no groups', () => {
    render(<Tally strokes={strokes(7)} size="strip" width={218} label="votes" />);
    const img = screen.getByRole('img', { name: 'votes' });
    expect(img.querySelectorAll('g')).toHaveLength(0);
    expect([...img.children].every((el) => el.tagName.toLowerCase() === 'path')).toBe(true);
  });
});

describe('AvoidControl', () => {
  it('is a plain button named by its label and described by its hint, never a toggle', () => {
    render(
      <AvoidControl
        label="Đã tránh được: Lướt điện thoại trên giường"
        hint="chạm mỗi khi bạn vừa tránh được"
        onPress={() => {}}
      />,
    );
    const button = screen.getByRole('button', { name: 'Đã tránh được: Lướt điện thoại trên giường' });
    expect(button).toHaveAttribute('type', 'button');
    expect(button).not.toHaveAttribute('aria-pressed');
    expect(button).toHaveAccessibleDescription('chạm mỗi khi bạn vừa tránh được');
  });

  it('looks the same whatever the hint says: the shape never reflects today', () => {
    const shape = (hint: string) => {
      const { container, unmount } = render(<AvoidControl label="Đã tránh được: x" hint={hint} onPress={() => {}} />);
      const html = container.querySelector('svg')?.outerHTML;
      unmount();
      return html;
    };
    expect(shape('chạm mỗi khi bạn vừa tránh được')).toBe(
      shape('hôm nay đã ghi 3 lần, chạm mỗi khi bạn vừa tránh được'),
    );
  });

  it('draws a hollow square with a plus, hidden from assistive tech', () => {
    const { container } = render(<AvoidControl label="x" hint="y" onPress={() => {}} />);
    const svg = container.querySelector('svg');
    expect(svg).toHaveAttribute('aria-hidden', 'true');
    expect(svg).toHaveAttribute('width', '28');
    expect(svg?.querySelector('rect')).toHaveAttribute('rx', '5');
    expect(svg?.querySelector('path')).toHaveAttribute('d', 'M10 14h8M14 10v8');
  });

  it('calls onPress on every tap and forwards its ref (focus after a plan starts)', async () => {
    const user = userEvent.setup();
    const onPress = vitest.fn();
    const ref = createRef<HTMLButtonElement>();
    render(<AvoidControl ref={ref} label="Đã tránh được: x" hint="y" onPress={onPress} />);
    const button = screen.getByRole('button', { name: 'Đã tránh được: x' });
    expect(ref.current).toBe(button);
    await user.click(button);
    await user.click(button);
    expect(onPress).toHaveBeenCalledTimes(2);
    ref.current?.focus();
    expect(button).toHaveFocus();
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
