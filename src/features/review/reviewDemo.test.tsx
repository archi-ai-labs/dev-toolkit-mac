// The demo on R1 (SPEC §14.8 acceptance "Demo R1 on Monday", "What the demo must show"): Monday
// 19/10/2026, the review week 12/10 to 18/10, through the whole app under StrictMode.
import { fireEvent, screen } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

vi.mock('../../platform/device', async (importOriginal) => {
  const real = await importOriginal<typeof import('../../platform/device')>();
  return { ...real, registerServiceWorker: vi.fn(), checkForAppUpdate: vi.fn(), requestPersist: vi.fn(async () => true) };
});

import { vi as copy } from '../../copy/vi';
import { makeDemoData } from '../../domain/seed';
import { setFixedNow } from '../../platform/clock';
import { newId } from '../../platform/ids';
import { useAppStore } from '../../store/appStore';
import { at, goBack, hashPath, renderApp, resetStores, settle } from '../../test/appHarness';

vi.setConfig({ testTimeout: 20_000 });

const r = copy.review;
const MONDAY = new Date(2026, 9, 19, 8, 0);
const WEEK = '2026-10-12';

beforeEach(() => setFixedNow(MONDAY));
afterEach(() => setFixedNow(null));

async function openDemoReview(week = WEEK) {
  resetStores(makeDemoData('2026-10-19', newId, MONDAY.toISOString()));
  useAppStore.setState({ profile: 'demo' });
  at('/identities', 0);
  window.history.pushState({ nepDepth: 1, reviewBase: 0 }, '', `#/review/${week}`);
  renderApp();
  await settle();
}

const button = (name: string | RegExp) => screen.getByRole('button', { name });

/** As in app/a11y.test.tsx: no duplicate ids, no idref pointing at nothing, one <h1> on screen. */
function expectIntegrity() {
  const ids = [...document.querySelectorAll('[id]')].map((e) => e.id);
  expect(ids.length, 'duplicate ids').toBe(new Set(ids).size);
  for (const el of document.querySelectorAll('[aria-describedby], [aria-labelledby], [aria-controls]')) {
    for (const a of ['aria-describedby', 'aria-labelledby', 'aria-controls']) {
      for (const id of (el.getAttribute(a) ?? '').split(/\s+/).filter(Boolean)) {
        expect(document.getElementById(id), `${a}=${id}`).not.toBeNull();
      }
    }
  }
  expect(document.querySelectorAll('h1')).toHaveLength(1);
}

describe('demo R1 on Monday', () => {
  it('quotes last week’s plan and asks about H5’s unanswered day first, with no "Để sau"', async () => {
    await openDemoReview();
    expect(screen.getByText(r.lead('12/10', '18/10'))).toBeInTheDocument();
    expect(screen.getByText(r.lastNext('Giãn cơ ngay khi thay quần áo'))).toBeInTheDocument();
    expect(screen.getByText(copy.today.backfillYesterday('Rót cốc nước để sẵn cạnh giường'))).toBeInTheDocument();
    expect(screen.queryByRole('button', { name: copy.today.backfillLater })).not.toBeInTheDocument();
  });

  it('gives every identity its row, a strip and "Tổng cộng n phiếu cho người này."', async () => {
    await openDemoReview();
    for (const statement of ['đọc sách', 'giữ sức khỏe', 'viết code cẩn thận']) {
      expect(button(r.identityEditName(statement))).toBeInTheDocument();
    }
    expect(screen.getAllByRole('img', { name: / phiếu cho người .+ lần trong tuần qua$/u }).length).toBeGreaterThan(0);
    expect(screen.getAllByText(/^Tổng cộng \d+ phiếu cho người này\.$/u).length).toBe(3);
  });

  it('H1 offers Nâng lên một chút over R1, H4 says it was missed twice, and no line grades the week', async () => {
    await openDemoReview();
    fireEvent.click(button(r.habit.adviceName(r.habit.upgrade, 'Mở sách, đọc 1 trang')));
    await settle();
    expect(hashPath()).toBe(`/review/${WEEK}`);
    expect(screen.getByRole('heading', { level: 2, name: copy.habit.level.upgradeTitle })).toBeInTheDocument();
    fireEvent.click(button(copy.common.cancel));
    await settle();

    expect(button(/^Trải thảm, giãn cơ 1 động tác/)).toHaveAccessibleName(
      `Trải thảm, giãn cơ 1 động tác ${r.habit.nowMissedTwice}`,
    );
    expect(document.body.textContent).not.toMatch(/trong 7|%|tuần trước có|tốt nhất/u);
  });

  it('P2 has both slip notes and opens B1; P1 opens B3, whose back returns to R1', async () => {
    await openDemoReview();
    const p2 = button(/^Bớt: Xem YouTube trên sofa/);
    expect(p2).toHaveAccessibleName(
      `Bớt: Xem YouTube trên sofa Đã tránh 2 lần trong tuần qua. ${copy.breakPlan.slipNotes('mệt sau giờ làm; vừa ăn tối xong')} ${copy.breakPlan.row.check}`,
    );
    const p1 = button(/^Bớt: Lướt điện thoại trên giường/);
    expect(p1.textContent).toMatch(/Đến lúc nhìn lại kế hoạch này\.$/u);

    fireEvent.click(p2);
    await settle();
    expect(hashPath()).toMatch(/^\/break\/[^/]+$/);
    await goBack();
    expect(hashPath()).toBe(`/review/${WEEK}`);

    fireEvent.click(button(/^Bớt: Lướt điện thoại trên giường/));
    await settle();
    expect(hashPath()).toMatch(/^\/break\/[^/]+\/reflect$/);
    fireEvent.click(button(copy.common.back));
    await settle();
    expect(hashPath()).toBe(`/review/${WEEK}`);
    expect(button(/^Bớt: Lướt điện thoại trên giường/)).toHaveFocus();
  });

  it('offers the re-run, dated by the last run 30 days ago', async () => {
    await openDemoReview();
    expect(screen.getByText(r.dayDue('19/09/2026'))).toBeInTheDocument();
    expect(button(r.dayOpen)).toBeInTheDocument();
  });

  it('keeps its ids and labels whole in both modes', async () => {
    await openDemoReview();
    expectIntegrity();
    for (const name of [r.weekHeading, r.plansHeading, r.dayHeading, r.notesHeading]) {
      expect(screen.getByRole('region', { name })).toBeInTheDocument();
    }
  });

  it('keeps its ids and labels whole in notes mode', async () => {
    await openDemoReview('2026-10-05');
    expectIntegrity();
  });

  it('last week reopens in notes mode with its three notes and nothing else', async () => {
    await openDemoReview('2026-10-05');
    expect(screen.getByRole('heading', { level: 1 })).toHaveTextContent(r.titlePast('05/10', '11/10'));
    expect(screen.getByRole('textbox', { name: r.helpedLabel })).toHaveValue('Để sách sẵn trên bàn ăn từ tối');
    expect(screen.getByRole('textbox', { name: r.hardLabel })).toHaveValue('Hai tối về muộn, quên giãn cơ');
    expect(screen.getByRole('textbox', { name: r.nextLabel })).toHaveValue('Giãn cơ ngay khi thay quần áo');
    expect(screen.queryByRole('img')).not.toBeInTheDocument();
    expect(screen.queryByRole('heading', { name: r.weekHeading })).not.toBeInTheDocument();
  });
});
