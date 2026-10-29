import { fireEvent, render, screen } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { useState } from 'react';
import { describe, expect, it, vi as vitest } from 'vitest';
import { vi } from '../copy/vi';
import { weekdayShort } from '../copy/format';
import { MAX_TEXT } from '../domain/textLimit';
import type { Schedule, Weekday } from '../domain/types';
import { Field, ScheduleField, Segmented, Switch, TextInput, TimeInput } from './Field';

// A computed specifier keeps node typings out of the app tsconfig (as in domain/purity.test.ts).
const fsModule: string = 'node:fs';
const fs = (await import(/* @vite-ignore */ fsModule)) as { readFileSync(path: string, encoding: 'utf8'): string };
// Vitest sets import.meta.dirname; a plain path because jsdom's URL is not the class node:fs accepts.
const here = (import.meta as ImportMeta & { dirname?: string }).dirname ?? 'src/ui';
const fieldCss = fs.readFileSync(`${here}/Field.module.css`, 'utf8');

const OPTIONS = [
  { value: 'system', label: 'System' },
  { value: 'light', label: 'Light' },
  { value: 'dark', label: 'Dark' },
] as const;
type Theme = (typeof OPTIONS)[number]['value'];

function ThemePicker(props: { initial: Theme | null; onChange?: (v: Theme) => void }) {
  const [value, setValue] = useState<Theme | null>(props.initial);
  return (
    <Segmented
      label="Theme"
      options={OPTIONS}
      value={value}
      onChange={(v) => {
        setValue(v);
        props.onChange?.(v);
      }}
    />
  );
}

describe('Segmented', () => {
  it('is a labelled radiogroup with one checked radio and a single tab stop', () => {
    render(<ThemePicker initial="light" />);
    const group = screen.getByRole('radiogroup', { name: 'Theme' });
    const radios = screen.getAllByRole('radio');
    expect(group).toContainElement(radios[0] ?? null);
    expect(radios.map((r) => r.getAttribute('aria-checked'))).toEqual(['false', 'true', 'false']);
    expect(radios.map((r) => r.tabIndex)).toEqual([-1, 0, -1]);
  });

  it('puts the first option in the tab order when nothing is selected', () => {
    render(<ThemePicker initial={null} />);
    expect(screen.getAllByRole('radio').map((r) => r.tabIndex)).toEqual([0, -1, -1]);
  });

  it('moves and selects with arrow keys, wrapping, and jumps with Home/End', async () => {
    const user = userEvent.setup();
    const onChange = vitest.fn();
    render(<ThemePicker initial="system" onChange={onChange} />);

    await user.tab();
    expect(screen.getByRole('radio', { name: 'System' })).toHaveFocus();

    await user.keyboard('{ArrowRight}');
    expect(onChange).toHaveBeenLastCalledWith('light');
    expect(screen.getByRole('radio', { name: 'Light' })).toHaveFocus();
    expect(screen.getByRole('radio', { name: 'Light' })).toHaveAttribute('aria-checked', 'true');

    await user.keyboard('{ArrowDown}{ArrowDown}');
    expect(onChange).toHaveBeenLastCalledWith('system');
    expect(screen.getByRole('radio', { name: 'System' })).toHaveFocus();

    await user.keyboard('{ArrowLeft}');
    expect(onChange).toHaveBeenLastCalledWith('dark');

    await user.keyboard('{Home}');
    expect(onChange).toHaveBeenLastCalledWith('system');
    await user.keyboard('{End}');
    expect(onChange).toHaveBeenLastCalledWith('dark');
    expect(screen.getByRole('radio', { name: 'Dark' })).toHaveAttribute('tabindex', '0');
  });

  it('selects on click and does not re-emit the current value', async () => {
    const user = userEvent.setup();
    const onChange = vitest.fn();
    render(<ThemePicker initial="light" onChange={onChange} />);
    await user.click(screen.getByRole('radio', { name: 'Light' }));
    expect(onChange).not.toHaveBeenCalled();
    await user.click(screen.getByRole('radio', { name: 'Dark' }));
    expect(onChange).toHaveBeenCalledWith('dark');
  });
});

function ScheduleHarness(props: { initial: Schedule; onChange: (s: Schedule) => void }) {
  const [value, setValue] = useState<Schedule>(props.initial);
  return (
    <ScheduleField
      label="Repeat"
      value={value}
      onChange={(s) => {
        setValue(s);
        props.onChange(s);
      }}
    />
  );
}

const dayButton = (d: Weekday) => screen.getByRole('button', { name: weekdayShort(d) });

describe('Segmented hint', () => {
  it('describes the radiogroup with its hint', () => {
    render(
      <Segmented label="Hand" hint="Moves the check to this side." options={OPTIONS} value="light" onChange={() => {}} />,
    );
    const group = screen.getByRole('radiogroup', { name: 'Hand' });
    expect(group).toHaveAccessibleDescription('Moves the check to this side.');
    expect(screen.getByText('Moves the check to this side.')).toBeVisible();
  });

  it('has no description without a hint', () => {
    render(<Segmented label="Hand" options={OPTIONS} value="light" onChange={() => {}} />);
    expect(screen.getByRole('radiogroup', { name: 'Hand' })).not.toHaveAttribute('aria-describedby');
  });
});

describe('ScheduleField', () => {
  it('emits the named schedules from the segmented options', async () => {
    const user = userEvent.setup();
    const onChange = vitest.fn();
    render(<ScheduleHarness initial={{ kind: 'daily' }} onChange={onChange} />);
    await user.click(screen.getByRole('radio', { name: vi.common.schedule.weekends }));
    expect(onChange).toHaveBeenLastCalledWith({ kind: 'weekends' });
    expect(screen.queryByRole('button', { name: weekdayShort(1) })).not.toBeInTheDocument();
  });

  it('reveals Monday-first day chips under "Chọn ngày" without emitting', async () => {
    const user = userEvent.setup();
    const onChange = vitest.fn();
    render(<ScheduleHarness initial={{ kind: 'weekdays' }} onChange={onChange} />);
    await user.click(screen.getByRole('radio', { name: vi.common.schedule.custom }));
    expect(onChange).not.toHaveBeenCalled();
    const chips = screen.getByRole('group', { name: vi.common.schedule.custom });
    expect(chips.textContent).toBe([1, 2, 3, 4, 5, 6, 0].map((d) => weekdayShort(d as Weekday)).join(''));
    expect([1, 2, 3, 4, 5].every((d) => dayButton(d as Weekday).getAttribute('aria-pressed') === 'true')).toBe(true);
    expect(dayButton(6)).toHaveAttribute('aria-pressed', 'false');
  });

  it('normalises picked days and keeps the chips open when they match a named schedule', async () => {
    const user = userEvent.setup();
    const onChange = vitest.fn();
    render(<ScheduleHarness initial={{ kind: 'custom', days: [1, 3] }} onChange={onChange} />);

    await user.click(dayButton(5));
    expect(onChange).toHaveBeenLastCalledWith({ kind: 'custom', days: [1, 3, 5] });

    await user.click(dayButton(2));
    await user.click(dayButton(4));
    expect(onChange).toHaveBeenLastCalledWith({ kind: 'weekdays' });
    // Still picking days: the chips stay and "Chọn ngày" stays checked.
    expect(dayButton(6)).toBeInTheDocument();
    expect(screen.getByRole('radio', { name: vi.common.schedule.custom })).toHaveAttribute('aria-checked', 'true');

    await user.click(dayButton(6));
    await user.click(dayButton(0));
    expect(onChange).toHaveBeenLastCalledWith({ kind: 'daily' });

    for (const d of [1, 2, 3, 4, 5] as const) await user.click(dayButton(d));
    expect(onChange).toHaveBeenLastCalledWith({ kind: 'weekends' });
  });

  // jsdom has no layout, so this pins the rule itself: seven tracks that may shrink below 44px.
  // A 44px minimum per chip needed 332px, and CN fell off a 360px phone in indented panels.
  it('shares the field width between the seven day chips instead of overflowing it', () => {
    const rule = (selector: string) => {
      const match = new RegExp(`(?:^|\\n)${selector.replace(/\./g, '\\.')}\\s*\\{([^}]*)\\}`).exec(fieldCss);
      return (match?.[1] ?? '').replace(/\s+/g, ' ');
    };
    expect(rule('.days')).toContain('display: grid;');
    expect(rule('.days')).toContain('grid-template-columns: repeat(7, minmax(0, 1fr));');
    expect(rule('.days .day')).toContain('min-inline-size: 0;');
    expect(rule('.days')).not.toContain('flex');
  });

  it('never emits an empty schedule', async () => {
    const user = userEvent.setup();
    const onChange = vitest.fn();
    render(<ScheduleHarness initial={{ kind: 'custom', days: [3] }} onChange={onChange} />);
    await user.click(dayButton(3));
    expect(onChange).not.toHaveBeenCalled();
    expect(dayButton(3)).toHaveAttribute('aria-pressed', 'true');
  });
});

describe('Field wiring', () => {
  it('labels the control and describes it with the hint and the error', () => {
    render(
      <Field label="Where" hint="A place you are at that moment." error="Write where you will do it.">
        {(c) => <TextInput {...c} />}
      </Field>,
    );
    const input = screen.getByRole('textbox', { name: 'Where' });
    expect(input).toHaveAttribute('aria-invalid', 'true');
    expect(input).toHaveAccessibleDescription('A place you are at that moment. Write where you will do it.');
  });

  it('keeps a fixed prefix out of the accessible name', () => {
    render(
      <Field label={vi.common.identityPrefix} hideLabel>
        {(c) => <TextInput {...c} prefix={vi.common.identityPrefix} defaultValue="reads" />}
      </Field>,
    );
    expect(screen.getByRole('textbox', { name: vi.common.identityPrefix })).toHaveValue('reads');
  });

  it('stops a text at MAX_TEXT, the longest a command stores, unless the caller sets its own cap', async () => {
    const user = userEvent.setup();
    render(
      <>
        <Field label="Where">{(c) => <TextInput {...c} />}</Field>
        <TextInput aria-label="Note" maxLength={200} />
        {/* MoreFields passes its optional cap through, often as undefined. */}
        <TextInput aria-label="Plan" maxLength={undefined} />
      </>,
    );
    const where = screen.getByRole('textbox', { name: 'Where' });
    expect(where).toHaveAttribute('maxlength', String(MAX_TEXT));
    expect(screen.getByRole('textbox', { name: 'Note' })).toHaveAttribute('maxlength', '200');
    expect(screen.getByRole('textbox', { name: 'Plan' })).toHaveAttribute('maxlength', String(MAX_TEXT));
    await user.click(where);
    await user.paste('x'.repeat(MAX_TEXT + 5));
    expect(where).toHaveValue('x'.repeat(MAX_TEXT));
  });

  it('maps the native time value to minutes and empty to undefined', () => {
    const onChange = vitest.fn();
    const { rerender } = render(<TimeInput value={405} onChange={onChange} aria-label="Time" />);
    const input = screen.getByLabelText('Time');
    expect(input).toHaveValue('06:45');
    fireEvent.change(input, { target: { value: '07:30' } });
    expect(onChange).toHaveBeenLastCalledWith(450);
    fireEvent.change(input, { target: { value: '' } });
    expect(onChange).toHaveBeenLastCalledWith(undefined);
    rerender(<TimeInput value={undefined} onChange={onChange} aria-label="Time" />);
    expect(input).toHaveValue('');
  });

  it('Switch is a named switch with aria-checked', async () => {
    const user = userEvent.setup();
    const onChange = vitest.fn();
    render(<Switch label="It happens to me" hint="An alarm ringing." checked={false} onChange={onChange} />);
    const sw = screen.getByRole('switch', { name: 'It happens to me' });
    expect(sw).toHaveAttribute('aria-checked', 'false');
    expect(sw).toHaveAccessibleDescription('An alarm ringing.');
    await user.click(sw);
    expect(onChange).toHaveBeenCalledWith(true);
  });
});
