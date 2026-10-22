import { describe, expect, it } from 'vitest';
import { vi as copy } from '../../copy/vi';
import { DomainError } from '../../domain/errors';
import type { PlanRow, PlanTask } from '../../domain/types';
import { atDailyCap, avoidHint, avoidToast, isDailyCapError, lineQ, pileLine } from './planLines';

const t = copy.breakPlan.row;
const LABEL = 'Lướt điện thoại trên giường';

const task = (id: string, text: string): PlanTask => ({ id, text, createdAt: '2026-10-13T00:00:00.000Z' });
const row = (over: Partial<PlanRow> = {}): PlanRow => ({
  planId: 'p1',
  total: 0,
  today: 0,
  recent: 0,
  strokes: [],
  line: null,
  ...over,
});

describe('Line P (pile)', () => {
  it('is the hint text, with no strip, while nothing was ever logged', () => {
    expect(pileLine(row(), LABEL)).toEqual({ kind: 'empty', text: 'Mỗi lần vừa tránh được, chạm vào ô có dấu cộng.' });
  });

  it('is the strip named with the total and the 4-week count, and counts the total', () => {
    const p = pileLine(row({ total: 12, recent: 9 }), LABEL);
    expect(p).toEqual({
      kind: 'strip',
      name: 'Kế hoạch bớt Lướt điện thoại trên giường: đã tránh 12 lần, 9 lần trong 4 tuần gần đây',
      count: 'Đã tránh 12 lần',
    });
  });

  it('keeps the strip and the all-time count when the last 4 weeks are empty', () => {
    expect(pileLine(row({ total: 3, recent: 0 }), LABEL)).toMatchObject({ kind: 'strip', count: 'Đã tránh 3 lần' });
  });
});

describe('Line Q', () => {
  it('is nothing when the plan has no next step', () => {
    expect(lineQ(null)).toBeNull();
  });

  it('check and review say what is due about the plan', () => {
    expect(lineQ({ kind: 'check' })).toEqual({ kind: 'check', text: 'Kế hoạch cần chỉnh một chút' });
    expect(lineQ({ kind: 'review' })).toEqual({ kind: 'review', text: 'Đến lúc nhìn lại kế hoạch này' });
  });

  it('a pending task reads "Làm một lần: …" with the text lowercased, keeping its id', () => {
    const q = lineQ({ kind: 'task', lever: 'block', task: task('t2', 'Đăng xuất mạng xã hội, không lưu mật khẩu') });
    expect(q).toEqual({ kind: 'task', taskId: 't2', text: 'Làm một lần: đăng xuất mạng xã hội, không lưu mật khẩu' });
  });

  it('keeps a leading proper name capitalised', () => {
    const q = lineQ({ kind: 'task', lever: 'hide', task: task('t1', 'YouTube: tắt tự động phát') });
    expect(q?.kind === 'task' ? q.text : '').toBe(t.taskLine('YouTube: tắt tự động phát'));
  });

  it('keeps a brand typed with one capital ("Youtube", "Tiktok")', () => {
    const q = lineQ({ kind: 'task', lever: 'block', task: task('t3', 'Youtube: tắt tự động phát') });
    expect(q?.kind === 'task' ? q.text : '').toBe('Làm một lần: Youtube: tắt tự động phát');
  });
});

describe('AvoidControl words and toasts', () => {
  it('the description holds today’s count, the control never does', () => {
    expect(avoidHint(0)).toBe('chạm mỗi khi bạn vừa tránh được');
    expect(avoidHint(3)).toBe('hôm nay đã ghi 3 lần, chạm mỗi khi bạn vừa tránh được');
  });

  it('the toast gives the new total, naming the identity when there is one', () => {
    expect(avoidToast(13, undefined)).toBe('Đã ghi thêm một lần tránh được. Tổng cộng 13 lần.');
    expect(avoidToast(13, 'giữ sức khỏe')).toBe(
      'Đã ghi thêm một lần tránh được, đúng với người giữ sức khỏe. Tổng cộng 13 lần.',
    );
  });

  it('never doubles the full stop of an identity saved as "đọc sách."', () => {
    expect(avoidToast(1, 'đọc sách.')).toBe('Đã ghi thêm một lần tránh được, đúng với người đọc sách. Tổng cộng 1 lần.');
  });

  it('the daily cap is 20', () => {
    expect(atDailyCap(row({ today: 19 }))).toBe(false);
    expect(atDailyCap(row({ today: 20 }))).toBe(true);
  });

  it('recognises only the dailyCap refusal', () => {
    expect(isDailyCapError(new DomainError('INVALID_INPUT', { reason: 'dailyCap' }))).toBe(true);
    expect(isDailyCapError(new DomainError('INVALID_INPUT', { reason: 'empty' }))).toBe(false);
    expect(isDailyCapError(new DomainError('PLAN_NOT_ACTIVE', { reason: 'dailyCap' }))).toBe(false);
    expect(isDailyCapError(new DomainError('INVALID_INPUT', 'dailyCap'))).toBe(false);
    expect(isDailyCapError(new Error('dailyCap'))).toBe(false);
  });
});
