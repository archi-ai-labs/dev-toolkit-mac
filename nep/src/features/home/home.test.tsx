// Hôm nay, where the Habits page opens: the real app on '#/'.
import { act, fireEvent, screen, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi as vitest } from 'vitest';
import { inLang, vi as copy } from '../../copy/vi';
import { done, habit } from '../../domain/__fixtures__/builders';
import { emptyData } from '../../domain/empty';
import { setFixedNow } from '../../platform/clock';
import { useUIStore } from '../../store/uiStore';
import { at, day, goBack, hashPath, NOW, renderApp, resetStores, settle, store, toast, TODAY, topDialog } from '../../test/appHarness';
import { HOLD_MS } from './HomeScreen';

const t = copy.home;
const A = habit('a', { anchor: { type: 'entry', id: 'e1' }, timeMin: 420, levels: [{ from: '2026-10-01', text: 'Đọc 1 trang', reason: 'start' }] });
const B = habit('b', { anchor: { type: 'entry', id: 'e1' }, timeMin: 1140, stackOrder: 2, levels: [{ from: '2026-10-01', text: 'Đi 100 bước', reason: 'start' }] });

const group = (name: string) => screen.queryByRole('heading', { level: 2, name: new RegExp(`${name}$`) })?.closest('section') ?? null;
const inGroup = (name: string) => within(group(name) as HTMLElement);
const tick = (action: string) => screen.getByRole('button', { name: copy.today.checkLabel(action) });
const onSky = (time: string, action: string) => screen.getByRole('button', { name: t.at(time, action) });

async function open(data = day({ habits: [A, B] }), path = '/') {
  resetStores(data);
  useUIStore.setState({ dayBase: 'home' });
  at(path);
  renderApp();
  await settle();
}

beforeEach(() => setFixedNow(NOW)); // 07:40
afterEach(() => {
  setFixedNow(null);
  Reflect.deleteProperty(globalThis, 'webkit');
});

/** The app around the page: answers the page's calls. */
function host(ok: boolean) {
  const postMessage = vitest.fn(async () => ({ ok }));
  (globalThis as { webkit?: unknown }).webkit = { messageHandlers: { nep: { postMessage } } };
  return postMessage;
}

describe('Hôm nay', () => {
  it('opens with what is left, what is late first, and the same habits on the sky', async () => {
    await open();
    expect(screen.getByRole('link', { name: copy.common.tabs.home })).toHaveAttribute('aria-current', 'page');
    expect(screen.getByText(t.left(2))).toBeInTheDocument();
    expect(screen.getByText(t.doneOf(0, 2))).toBeInTheDocument();
    expect(inGroup(t.group.late).getByRole('button', { name: 'Đọc 1 trang' })).toBeInTheDocument();
    expect(inGroup(t.group.upcoming).getByRole('button', { name: 'Đi 100 bước' })).toBeInTheDocument();
    expect(onSky('07:00', 'Đọc 1 trang')).toHaveAttribute('aria-pressed', 'false');
    expect(onSky('19:00', 'Đi 100 bước')).toHaveAttribute('aria-pressed', 'false');
  });

  it('a tick logs it, counts at once, and the row moves to Đã xong a moment later with its focus', async () => {
    await open();
    tick('Đọc 1 trang').focus();
    fireEvent.click(tick('Đọc 1 trang'));
    expect(store().checkIns[`a|${TODAY}`]?.status).toBe('done');
    expect(screen.getByText(t.left(1))).toBeInTheDocument();
    expect(inGroup(t.group.late).getByRole('button', { name: 'Đọc 1 trang' })).toBeInTheDocument();
    await settle(HOLD_MS + 60);
    expect(group(t.group.late)).toBeNull();
    expect(inGroup(t.group.done).getByRole('button', { name: 'Đọc 1 trang' })).toBeInTheDocument();
    expect(tick('Đọc 1 trang')).toHaveFocus();
  });

  it('a second press in the same place takes the tick back, not the next habit’s', async () => {
    await open();
    fireEvent.click(tick('Đọc 1 trang'));
    fireEvent.click(tick('Đọc 1 trang'));
    expect(store().checkIns[`a|${TODAY}`]).toBeUndefined();
    expect(store().checkIns[`b|${TODAY}`]).toBeUndefined();
  });

  it('the mark on the sky ticks it too, and Hoàn tác takes it back', async () => {
    await open();
    fireEvent.click(onSky('19:00', 'Đi 100 bước'));
    expect(tick('Đi 100 bước')).toHaveAttribute('aria-pressed', 'true');
    act(() => toast()?.actions?.find((a) => a.undo)?.onClick());
    expect(tick('Đi 100 bước')).toHaveAttribute('aria-pressed', 'false');
  });

  it('says so when all is done', async () => {
    await open(day({ habits: [A, B], data: { checkIns: { [`a|${TODAY}`]: done('a', TODAY), [`b|${TODAY}`]: done('b', TODAY) } } }));
    expect(screen.getAllByRole('status')[0]).toHaveTextContent(t.allDone);
  });

  it('opens a habit over itself, and back closes it onto Hôm nay', async () => {
    await open();
    fireEvent.click(inGroup(t.group.late).getByRole('button', { name: 'Đọc 1 trang' }));
    await settle();
    expect(hashPath()).toBe('/habit/a');
    expect(topDialog()).toBeInTheDocument();
    expect(screen.getByText(t.left(2))).toBeInTheDocument();
    await goBack();
    expect(hashPath()).toBe('/');
  });

  it('Cả ngày still has the whole timeline, and a sheet opened there goes back there', async () => {
    await open();
    fireEvent.click(screen.getByRole('link', { name: copy.common.tabs.today }));
    await settle();
    expect(hashPath()).toBe('/day');
    fireEvent.click(screen.getByRole('button', { name: /Ăn sáng/ }));
    await settle();
    expect(hashPath()).toBe('/entry/e2');
    expect(screen.queryByText(t.left(2))).toBeNull();
    await goBack();
    expect(hashPath()).toBe('/day');
  });
});

describe('adding', () => {
  it('in Dev Buddy opens the chat with words in its box, and changes nothing itself', async () => {
    await open();
    const post = host(true);
    const before = store();
    fireEvent.click(screen.getByRole('button', { name: t.addWithBuddy }));
    await settle();
    expect(post).toHaveBeenCalledWith({ op: 'ask', value: t.askWords });
    expect(store()).toBe(before);
    expect(toast()).toBeNull();
  });

  it('says where to turn the buddy on when it is off', async () => {
    await open();
    host(false);
    fireEvent.click(screen.getByRole('button', { name: t.addWithBuddy }));
    await settle();
    expect(toast()?.text).toBe(t.buddyOff);
  });

  it('step by step is still there', async () => {
    await open();
    fireEvent.click(screen.getByRole('button', { name: t.addYourself }));
    await settle();
    expect(hashPath()).toMatch(/^\/new\//);
  });
});

describe('with no habit yet', () => {
  it('a first run opens on one question; a small answer goes to the buddy', async () => {
    await open(emptyData(NOW.toISOString()));
    expect(hashPath()).toBe('/');
    expect(screen.getByRole('heading', { name: t.emptyTitle })).toBeInTheDocument();
    expect(screen.queryByRole('button', { name: t.addWithBuddy })).toBeNull();
    const post = host(true);
    fireEvent.click(screen.getByRole('button', { name: new RegExp(t.starters[1].action) }));
    await settle();
    expect(post).toHaveBeenCalledWith({ op: 'ask', value: t.starters[1].words });
  });

  it('Tự thêm từng bước starts with the welcome, which keeps the way back', async () => {
    await open(emptyData(NOW.toISOString()));
    fireEvent.click(screen.getByRole('button', { name: t.addYourself }));
    await settle();
    expect(hashPath()).toBe('/onboarding');
    fireEvent.click(screen.getByRole('link', { name: copy.common.tabs.home }));
    await settle();
    expect(screen.getByRole('heading', { name: t.emptyTitle })).toBeInTheDocument();
  });
});

describe('English', () => {
  const en = inLang('en');
  it('has every string of Hôm nay, and leaves the rest as it is', () => {
    const same = (a: unknown, b: unknown, path: string): string[] =>
      typeof a === 'string' || typeof a === 'function'
        ? a === b || typeof a !== typeof b ? [path] : []
        : Object.keys(a as object).flatMap((k) => same((a as never)[k], (b as never)[k], `${path}.${k}`));
    expect(same(copy.home, en.home, 'home').filter((p) => !p.endsWith('.icon'))).toEqual([]);
    expect(en.wizard).toBe(copy.wizard);
    expect(en.home.left(3)).toBe('3 to go');
  });
});
