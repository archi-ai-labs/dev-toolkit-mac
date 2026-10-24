import { useId, useRef, useState } from 'react';
import { paths, useNav } from '../../app/routes';
import { vi } from '../../copy/vi';
import { updateSettings } from '../../domain/commands';
import { diffDays, logicalToday } from '../../domain/time';
import type { DateKey, ISODateTime, Minute, Settings } from '../../domain/types';
import { tap } from '../../platform/device';
import { canVibrate, isAndroid, isIOS, isNative, isStandalone } from '../../platform/env';
import { apply, useAppStore } from '../../store/appStore';
import { exportBackup, switchProfile, wipeAll } from '../../store/persistence';
import { useProgress, useSettings, useToday } from '../../store/selectors';
import { showToast } from '../../store/uiStore';
import { Button } from '../../ui/Button';
import { Field, Segmented, Switch, TimeInput } from '../../ui/Field';
import { RowButton, Screen, SectionHeading } from '../../ui/Layout';
import { Dialog } from '../../ui/Overlay';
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
    haptics: canVibrate() || !web,
    // Safari and the home-screen app keep separate storage, so data has to travel by file.
    iosSafari: web && ios && !standalone,
    // "Màn hình chính" is a phone idea: desktop browsers get no install steps.
    install: web && !standalone ? (ios ? 'ios' : isAndroid() ? 'android' : null) : null,
  } as const;
}

/** T3 Cài đặt (#/settings). SPEC §4 T3. */
export function SettingsScreen() {
  const [platform] = useState(readPlatform);

  return (
    <Screen title={t.title}>
      <MethodGroup />
      <LookGroup haptics={platform.haptics} />
      <DayGroup />
      <DataGroup iosSafari={platform.iosSafari} install={platform.install} />
      <DemoGroup />
      <WipeGroup />
      <p className={s.credit}>{vi.about.credit}</p>
    </Screen>
  );
}

function MethodGroup() {
  const { go } = useNav();
  return (
    <section className={s.group}>
      <SectionHeading>{t.method.heading}</SectionHeading>
      <RowButton label={t.method.about} chevron onClick={() => go(paths.about)} />
      <RowButton label={t.method.editDay} chevron onClick={() => go(paths.editDay)} />
    </section>
  );
}

const THEMES: readonly Settings['theme'][] = ['system', 'light', 'dark'];
const HANDS: readonly Settings['handedness'][] = ['right', 'left'];

function LookGroup({ haptics }: { haptics: boolean }) {
  const settings = useSettings();

  // App.tsx mirrors settings.theme onto <html data-theme> and the first-paint hint.
  const setTheme = (theme: Settings['theme']) => apply(updateSettings, { theme });
  const setHand = (handedness: Settings['handedness']) => apply(updateSettings, { handedness });
  const setHaptics = (on: boolean) => {
    apply(updateSettings, { haptics: on });
    // Turning it on answers with the buzz it enables.
    if (on) tap(true);
  };

  return (
    <section className={s.group}>
      <SectionHeading>{t.look.heading}</SectionHeading>
      <div className={s.stack}>
        {/* The group heading already says "Giao diện"; the control keeps it as its name. */}
        <Segmented
          label={t.look.theme}
          hideLabel
          options={THEMES.map((v) => ({ value: v, label: t.look.themeOptions[v] }))}
          value={settings.theme}
          onChange={setTheme}
        />
        <Segmented
          label={t.look.hand}
          hint={t.look.handHint}
          options={HANDS.map((v) => ({ value: v, label: t.look.handOptions[v] }))}
          value={settings.handedness}
          onChange={setHand}
        />
        {haptics && <Switch label={t.look.haptics} checked={settings.haptics} onChange={setHaptics} />}
      </div>
    </section>
  );
}

function DayGroup() {
  const dayStartMin = useSettings().dayStartMin;
  return (
    <section className={s.group}>
      <SectionHeading>{t.day.heading}</SectionHeading>
      <Field label={t.day.start} hint={t.day.startHint}>
        {(c) => (
          <TimeInput
            {...c}
            value={dayStartMin}
            // A cleared field keeps the current start: the day always has one.
            onChange={(v) => {
              if (v !== undefined && v !== dayStartMin) apply(updateSettings, { dayStartMin: v });
            }}
          />
        )}
      </Field>
    </section>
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
        () => showToast({ text: t.data.backupFailed }),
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
  // The demo's own progress knows nothing of the real backups, so its "last backup" line would be
  // wrong; the note says what a backup made from here contains instead.
  const demo = useAppStore((st) => st.profile === 'demo');

  return (
    <section className={s.group}>
      <SectionHeading>{t.data.heading}</SectionHeading>
      <div className={s.stack}>
        <div className={s.text}>
          <p className={s.body}>{t.data.note}</p>
          {demo ? (
            <p className={s.meta}>{t.data.demoNote}</p>
          ) : (
            <p className={s.meta}>{t.data.lastBackup(lastBackupWhen(progress.lastExportAt, today, dayStartMin))}</p>
          )}
        </div>
        <div className={s.actions}>
          <Button variant="secondary" onClick={backup}>
            {vi.common.exportBackup}
          </Button>
        </div>
      </div>
      <RowButton label={vi.common.importBackup} chevron onClick={() => go(paths.importFlow)} />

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
    </section>
  );
}

function DemoGroup() {
  const { go } = useNav();
  const demo = useAppStore((st) => st.profile === 'demo');
  const [busy, setBusy] = useState(false);
  const noteId = useId();

  const toggle = async () => {
    if (busy) return;
    setBusy(true);
    try {
      await switchProfile(demo ? 'real' : 'demo');
      go(paths.today);
    } catch {
      showToast({ text: t.demo.failed });
    } finally {
      setBusy(false);
    }
  };

  return (
    <section className={s.group}>
      <SectionHeading>{t.demo.heading}</SectionHeading>
      <div className={s.text}>
        {/* A cautious user may keep away from the sample for fear of losing the real data. */}
        {demo ? null : (
          <p id={noteId} className={s.meta}>
            {t.demo.note}
          </p>
        )}
        <div className={s.actions}>
          <Button
            variant="text"
            aria-busy={busy || undefined}
            aria-describedby={demo ? undefined : noteId}
            onClick={() => void toggle()}
          >
            {demo ? t.demo.exit : t.demo.enter}
          </Button>
        </div>
      </div>
    </section>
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
      // Writes a 'prewipe' snapshot, then resets to emptyData; onboarding starts over.
      await wipeAll();
      setOpen(false);
      go(paths.onboarding.welcome, { replace: true });
    } catch {
      setOpen(false);
      showToast({ text: t.wipe.failed });
    } finally {
      setBusy(false);
    }
  };

  return (
    <section className={s.group}>
      <SectionHeading>{t.wipe.heading}</SectionHeading>
      <div className={s.actions}>
        <Button variant="text" onClick={() => setOpen(true)}>
          {t.wipe.open}
        </Button>
      </div>
      <Dialog
        open={open}
        title={t.wipe.title}
        body={demo ? t.wipe.bodyDemo : t.wipe.body}
        onClose={() => setOpen(false)}
        actions={[
          { label: t.wipe.confirm, onClick: () => void confirm() },
          { label: vi.common.cancel, onClick: () => setOpen(false) },
        ]}
      />
    </section>
  );
}
