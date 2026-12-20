import { useId } from 'react';
import { paths, useNav } from '../../app/routes';
import { vi } from '../../copy/vi';
import { answerReminderAsk, updateSettings } from '../../domain/commands';
import { reminderIcs, reminderMin } from '../../domain/reminder';
import { makeCtx } from '../../platform/clock';
import { exportFile } from '../../platform/device';
import { apply, useAppStore } from '../../store/appStore';
import { showToast } from '../../store/uiStore';
import { TimeInput } from '../../ui/Field';
import { Screen, StepHeader } from '../../ui/Layout';
import { ButtonRow } from './SettingsScreen';
import r from './ReminderScreen.module.css';
import s from './SettingsScreen.module.css';

const t = vi.settings.reminder;

/** T3b Nhắc ghi lại (#/settings/reminder). SPEC §4 T3b. The app sends no notification: the phone's own
 *  calendar rings, from a file with one daily event that the user adds once. */
export function ReminderScreen() {
  const nav = useNav();
  const data = useAppStore((st) => st.data);
  const { min, beforeBed } = reminderMin(data);
  const timeId = useId();
  const hintId = useId();

  const addToCalendar = async () => {
    const ctx = makeCtx(data.settings.dayStartMin);
    const ics = reminderIcs({ min, today: ctx.today, now: ctx.now, createdAt: data.createdAt, title: t.eventTitle, note: t.eventNote });
    const result = await exportFile(t.fileName, ics, 'text/calendar');
    if (result === 'cancelled') return;
    // The time shown becomes the one kept, and the card on Ngày has its answer.
    const st = useAppStore.getState().data;
    if (st.settings.reminderMin === undefined) apply(updateSettings, { reminderMin: min });
    if (st.progress.reminderAskedOn === undefined) apply(answerReminderAsk, {});
    showToast({ text: t.made });
  };

  return (
    <Screen title={t.title} focusTitle header={<StepHeader onBack={() => nav.back(paths.settings)} />}>
      <ul className={s.card}>
        <li className={s.item}>
          <div className={s.row}>
            <span className={s.rowText}>
              <label htmlFor={timeId} className={s.rowTitle}>
                {t.time}
              </label>
              {beforeBed ? (
                <span id={hintId} className={s.rowSub}>
                  {t.beforeBed}
                </span>
              ) : null}
            </span>
            <span className={s.timeBox}>
              <TimeInput
                id={timeId}
                aria-describedby={beforeBed ? hintId : undefined}
                value={min}
                // A cleared field keeps the time shown: the reminder always has one.
                onChange={(v) => {
                  if (v !== undefined && v !== data.settings.reminderMin) apply(updateSettings, { reminderMin: v });
                }}
              />
            </span>
          </div>
        </li>
        <ButtonRow label={t.calendar} sub={t.calendarSub} onClick={() => void addToCalendar()} />
      </ul>
      <div className={r.hints}>
        <p className={s.rowSub}>{t.changeHint}</p>
        <p className={s.rowSub}>{t.openHint}</p>
      </div>
    </Screen>
  );
}
