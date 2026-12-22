import { useId, useRef, useState, type ReactNode } from 'react';
import { paths, useNav } from '../../app/routes';
import { formatMin } from '../../copy/format';
import { capitalizeFirst } from '../../copy/sentences';
import { vi } from '../../copy/vi';
import { updateSettings } from '../../domain/commands';
import { reminderMin } from '../../domain/reminder';
import { diffDays, logicalToday } from '../../domain/time';
import type { DateKey, ISODateTime, Minute, Settings } from '../../domain/types';
import { tap } from '../../platform/device';
import { canVibrate, isAndroid, isIOS, isNative, isStandalone } from '../../platform/env';
import { inDevBuddy } from '../../platform/host';
import { canPlaySound, playCue } from '../../platform/sound';
import { apply, useAppStore } from '../../store/appStore';
import { exportBackup, switchProfile, wipeAll } from '../../store/persistence';
import { useProgress, useSettings, useToday } from '../../store/selectors';
import { showToast, useUIStore } from '../../store/uiStore';
import { Button } from '../../ui/Button';
import { cx } from '../../ui/cx';
import { Switch, TimeInput } from '../../ui/Field';
import { Icon } from '../../ui/Icon';
import { Screen, SectionHeading } from '../../ui/Layout';
import { Dialog } from '../../ui/Overlay';
import { ActionRow, ActionRows } from '../../ui/SheetPages';
import s from './SettingsScreen.module.css';

const t = vi.settings;

/** "chưa có" | "hôm nay" | "{n} ngày trước", counted in logical days. */
function lastBackupWhen(lastExportAt: ISODateTime | undefined, today: DateKey, dayStartMin: Minute): string {
  const at = lastExportAt ? new Date(lastExportAt) : undefined;
  if (!at || Number.isNaN(at.getTime())) return t.data.lastBackupNever;
  const days = diffDays(today, logicalToday(at, dayStartMin));
  return days <= 0 ? t.data.lastBackupToday : t.data.lastBackupDaysAgo(days);
}

/** What the device can do, read once: none of it changes while the screen is open. */
function readPlatform() {
  const web = !isNative();
  const ios = isIOS();
  const standalone = isStandalone();
  return {
    // In Dev Buddy the panel has the theme, and a Mac neither vibrates nor is held in a hand.
    panel: inDevBuddy(),
    haptics: (canVibrate() || !web) && !inDevBuddy(),
    sound: canPlaySound(),
    // Safari and the home-screen app keep separate storage, so data has to travel by file.
    iosSafari: web && ios && !standalone,
    // "Màn hình chính" is a phone idea: desktop browsers get no install steps.
    install: web && !standalone ? (ios ? 'ios' : isAndroid() ? 'android' : null) : null,
  } as const;
}

/** T3 Cài đặt (#/settings). SPEC §4 T3. Groups of rows on cards, each row a name at the left and its
 *  value or control at the right; deleting everything sits apart at the bottom, in --color-danger. */
export function SettingsScreen() {
  const [platform] = useState(readPlatform);

  return (
    <Screen title={t.title} wide>
      <UpdateRow />
      <div className={s.columns}>
        <div>
          <DayGroup />
          <LookGroup {...platform} />
        </div>
        <div>
          <DataGroup iosSafari={platform.iosSafari} install={platform.install} />
          <MethodGroup />
          <WipeGroup />
          <p className={s.credit}>{vi.about.credit}</p>
        </div>
      </div>
    </Screen>
  );
}

/** A group: its Mục heading over a card of rows. */
/** While a downloaded version waits: the update toast is easy to lose (the next toast replaces it),
 *  and this row keeps the way to it. */
function UpdateRow() {
  const reload = useUIStore((st) => st.updateReady);
  if (!reload) return null;
  return (
    <div className={cx(s.card, s.update)}>
      <span className={s.updateIcon} aria-hidden="true">
        <Icon name="refresh" size={20} />
      </span>
      <p className={s.rowTitle}>{t.updateReady}</p>
      <Button size="sm" block={false} onClick={reload}>
        {vi.status.update.reload}
      </Button>
    </div>
  );
}

function Group({ heading, children, after }: { heading: string; children: ReactNode; after?: ReactNode }) {
  const headingId = useId();
  return (
    <section className={s.group} aria-labelledby={headingId}>
      <SectionHeading id={headingId}>{heading}</SectionHeading>
      <ul className={s.card}>{children}</ul>
      {after}
    </section>
  );
}

/** A row that does something (opens a screen, makes a backup): a button named by `label`, described by
 *  its line and its value. `attention` adds the yellow "!" used for what still needs doing. */
export function ButtonRow(props: {
  label: string;
  sub?: string;
  value?: string;
  /** How the value is read, when the short visible value needs its sentence. */
  valueSpoken?: string;
  attention?: boolean;
  busy?: boolean;
  chevron?: boolean;
  onClick: () => void;
}) {
  const { label, sub, value, valueSpoken, attention, busy, chevron = true, onClick } = props;
  const subId = useId();
  const valueId = useId();
  const describedBy = [sub ? subId : undefined, value || valueSpoken ? valueId : undefined].filter(Boolean).join(' ');
  return (
    <li className={s.item}>
      <button
        type="button"
        className={s.row}
        aria-label={label}
        aria-describedby={describedBy || undefined}
        aria-busy={busy || undefined}
        onClick={onClick}
      >
        <span className={s.rowText}>
          <span className={s.rowTitle}>{label}</span>
          {sub ? (
            <span id={subId} className={s.rowSub}>
              {sub}
            </span>
          ) : null}
        </span>
        {value || valueSpoken ? (
          <span id={valueId} className={s.value}>
            {valueSpoken ? <span className="visually-hidden">{valueSpoken}</span> : null}
            {value ? <span aria-hidden={valueSpoken ? true : undefined}>{value}</span> : null}
          </span>
        ) : null}
        {attention ? (
          <span className={s.attention} aria-hidden="true">
            !
          </span>
        ) : null}
        {chevron ? <Icon name="chevron" size={18} /> : null}
      </button>
    </li>
  );
}

/** A choice from a short list: the current value at the right, and the device's own picker over the
 *  whole row (a native <select>, so a tap opens it and it reads as one control). */
function SelectRow<T extends string>(props: {
  label: string;
  sub?: string;
  value: T;
  options: readonly { value: T; label: string }[];
  onChange: (value: T) => void;
}) {
  const { label, sub, value, options, onChange } = props;
  const id = useId();
  const subId = useId();
  return (
    <li className={s.item}>
      <div className={cx(s.row, s.selectRow)}>
        <span className={s.rowText}>
          <label htmlFor={id} className={s.rowTitle}>
            {label}
          </label>
          {sub ? (
            <span id={subId} className={s.rowSub}>
              {sub}
            </span>
          ) : null}
        </span>
        <span className={s.value} aria-hidden="true">
          {options.find((o) => o.value === value)?.label}
        </span>
        <Icon name="chevron" size={18} />
        {/* lint-ui-allow custom-dropdown only in a browser: Dev Buddy hides both rows that use it (LookGroup, panel) */}
        <select
          id={id}
          className={s.select}
          value={value}
          aria-describedby={sub ? subId : undefined}
          onChange={(e) => onChange(e.currentTarget.value as T)}
        >
          {options.map((o) => (
            <option key={o.value} value={o.value}>
              {o.label}
            </option>
          ))}
        </select>
      </div>
    </li>
  );
}

const THEMES: readonly Settings['theme'][] = ['system', 'light', 'dark'];
const HANDS: readonly Settings['handedness'][] = ['right', 'left'];

function LookGroup({ panel, haptics, sound }: { panel: boolean; haptics: boolean; sound: boolean }) {
  const settings = useSettings();

  // App.tsx mirrors settings.theme onto <html data-theme> and the first-paint hint.
  const setTheme = (theme: Settings['theme']) => apply(updateSettings, { theme });
  const setHand = (handedness: Settings['handedness']) => apply(updateSettings, { handedness });
  const setHaptics = (on: boolean) => {
    apply(updateSettings, { haptics: on });
    // Turning it on answers with the buzz it enables.
    if (on) tap(true);
  };
  const setSound = (on: boolean) => {
    apply(updateSettings, { sound: on });
    if (on) playCue('stroke', true);
  };

  return (
    <Group heading={t.look.heading}>
      {!panel && <SelectRow
        label={t.look.theme}
        value={settings.theme}
        options={THEMES.map((v) => ({ value: v, label: t.look.themeOptions[v] }))}
        onChange={setTheme}
      />}
      {!panel && <SelectRow
        label={t.look.hand}
        sub={t.look.handHint}
        value={settings.handedness}
        options={HANDS.map((v) => ({ value: v, label: t.look.handOptions[v] }))}
        onChange={setHand}
      />}
      {haptics && (
        <li className={s.item}>
          <Switch label={t.look.haptics} checked={settings.haptics} onChange={setHaptics} />
        </li>
      )}
      {sound && (
        <li className={s.item}>
          <Switch label={t.look.sound} checked={settings.sound} onChange={setSound} />
        </li>
      )}
      {/* Ngày's sky moves without end while this is on: the way to stop it (WCAG 2.2.2). */}
      <li className={s.item}>
        <Switch
          label={t.look.skyMotion}
          hint={t.look.skyMotionHint}
          checked={settings.skyMotion}
          onChange={(on) => apply(updateSettings, { skyMotion: on })}
        />
      </li>
    </Group>
  );
}

function DayGroup() {
  const { go } = useNav();
  const dayStartMin = useSettings().dayStartMin;
  const reminder = reminderMin(useAppStore((st) => st.data));
  const demo = useAppStore((st) => st.profile) === 'demo';
  const id = useId();
  const hintId = useId();
  return (
    <Group heading={t.day.heading}>
      <li className={s.item}>
        <div className={s.row}>
          <span className={s.rowText}>
            <label htmlFor={id} className={s.rowTitle}>
              {t.day.start}
            </label>
            <span id={hintId} className={s.rowSub}>
              {t.day.startHint}
            </span>
          </span>
          <span className={s.timeBox}>
            <TimeInput
              id={id}
              aria-describedby={hintId}
              value={dayStartMin}
              // A cleared field keeps the current start: the day always has one.
              onChange={(v) => {
                if (v !== undefined && v !== dayStartMin) apply(updateSettings, { dayStartMin: v });
              }}
            />
          </span>
        </div>
      </li>
      {/* Not in the demo: the reminder belongs to the real profile. */}
      {!demo && <ButtonRow label={t.reminder.row} value={formatMin(reminder.min)} onClick={() => go(paths.reminder)} />}
      <ButtonRow label={t.method.editDay} onClick={() => go(paths.editDay)} />
    </Group>
  );
}

/** Shared by both "Sao lưu ra tệp" buttons. Nothing is awaited before exportBackup(): Safari drops
 *  the user activation that Web Share needs across an await. In the demo the file still holds the
 *  real data (the sample never goes into a backup), and the toast says so. */
function useBackup(): () => void {
  const busy = useRef(false);
  const demo = useAppStore((st) => st.profile === 'demo');
  return () => {
    if (busy.current) return;
    busy.current = true;
    exportBackup()
      .then(
        (result) => {
          if (result !== 'cancelled') showToast({ text: demo ? t.data.backupDoneDemo : t.data.backupDone });
        },
        () => showToast({ text: t.data.backupFailed, tone: 'error' }),
      )
      .finally(() => {
        busy.current = false;
      });
  };
}

function DataGroup({ iosSafari, install }: { iosSafari: boolean; install: 'ios' | 'android' | null }) {
  const { go } = useNav();
  const progress = useProgress();
  const dayStartMin = useSettings().dayStartMin;
  const { today } = useToday();
  const backup = useBackup();
  // The demo's own progress knows nothing of the real backups, so its "last backup" value would be
  // wrong; the line says what a backup made from here contains instead.
  const demo = useAppStore((st) => st.profile === 'demo');
  const when = lastBackupWhen(progress.lastExportAt, today, dayStartMin);

  return (
    <Group
      heading={t.data.heading}
      after={
        <>
          {iosSafari && (
            <div className={s.block}>
              <h3 className={s.subheading}>{t.data.iosTitle}</h3>
              <p className={s.body}>{t.data.iosBody}</p>
              <div className={s.actions}>
                <Button variant="secondary" onClick={backup}>
                  {vi.common.exportBackup}
                </Button>
              </div>
            </div>
          )}
          {install && (
            <div className={s.block}>
              <h3 className={s.subheading}>{t.data.installTitle}</h3>
              {install === 'ios' ? (
                <ol className={s.steps}>
                  {t.data.iosSteps.map((step) => (
                    <li key={step}>{step}</li>
                  ))}
                </ol>
              ) : (
                <p className={s.body}>{t.data.androidStep}</p>
              )}
            </div>
          )}
        </>
      }
    >
      {demo ? (
        <ButtonRow label={vi.common.exportBackup} sub={t.data.demoNote} chevron={false} onClick={backup} />
      ) : (
        <ButtonRow
          label={vi.common.exportBackup}
          sub={t.data.note}
          value={capitalizeFirst(when)}
          valueSpoken={t.data.lastBackup(when)}
          attention={!progress.lastExportAt}
          chevron={false}
          onClick={backup}
        />
      )}
      <ButtonRow label={vi.common.importBackup} onClick={() => go(paths.importFlow)} />
      <DemoRow />
    </Group>
  );
}

/** "Xem thử dữ liệu mẫu", or "Thoát dữ liệu mẫu" inside the demo. */
function DemoRow() {
  const { go } = useNav();
  const demo = useAppStore((st) => st.profile === 'demo');
  const [busy, setBusy] = useState(false);

  const toggle = async () => {
    if (busy) return;
    setBusy(true);
    try {
      await switchProfile(demo ? 'real' : 'demo');
      go(paths.today);
    } catch {
      showToast({ text: t.demo.failed, tone: 'error' });
    } finally {
      setBusy(false);
    }
  };

  // A cautious user may keep away from the sample for fear of losing the real data: the line says not.
  return (
    <ButtonRow
      label={demo ? t.demo.exit : t.demo.enter}
      sub={demo ? undefined : t.demo.note}
      busy={busy}
      onClick={() => void toggle()}
    />
  );
}

function MethodGroup() {
  const { go } = useNav();
  return (
    <Group heading={t.method.heading}>
      <ButtonRow label={t.method.about} onClick={() => go(paths.about)} />
    </Group>
  );
}

function WipeGroup() {
  const { go } = useNav();
  const demo = useAppStore((st) => st.profile === 'demo');
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState(false);

  const confirm = async () => {
    if (busy) return;
    setBusy(true);
    try {
      // Resets to emptyData and deletes every snapshot and leftover copy; onboarding starts over.
      await wipeAll();
      setOpen(false);
      go(paths.onboarding.welcome, { replace: true });
    } catch {
      setOpen(false);
      showToast({ text: t.wipe.failed, tone: 'error' });
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className={s.wipe}>
      <ActionRows>
        <ActionRow title={t.wipe.open} tone="danger" onClick={() => setOpen(true)} />
      </ActionRows>
      <Dialog
        open={open}
        title={t.wipe.title}
        body={demo ? t.wipe.bodyDemo : t.wipe.body}
        onClose={() => setOpen(false)}
        actions={[
          // lint-ui-allow confirm-delete-and-edit confirm() is the function above, run from the app's own Dialog
          { label: t.wipe.confirm, onClick: () => void confirm() },
          { label: vi.common.cancel, onClick: () => setOpen(false) },
        ]}
      />
    </div>
  );
}
