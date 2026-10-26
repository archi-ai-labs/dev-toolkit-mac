import { useEffect, useRef, useState, type CSSProperties } from 'react';
import { paths, useNav } from '../../app/routes';
import { vi } from '../../copy/vi';
import { createBookends } from '../../domain/commands';
import { isIOS, isNative, isStandalone } from '../../platform/env';
import { apply } from '../../store/appStore';
import { switchProfile } from '../../store/persistence';
import { Button } from '../../ui/Button';
import { Icon, type IconName } from '../../ui/Icon';
import { Screen } from '../../ui/Layout';
import { DawnArt } from './art';
import { useStepTo } from './flow';
import s from './Welcome.module.css';

/** One small mark per part of onboarding, in the order of vi.onboarding.welcome.path. */
const PATH_ICONS: readonly IconName[] = ['clock', 'self', 'sprout'];

/** The line through the three marks, from the first centre to the last (viewBox 200 × 34): two waves,
 *  crossing the middle mark. */
const WAVE = 'M0 17C25 -6 75 40 100 17C125 -6 175 40 200 17';
/** When the line starts drawing (as the dawn scene settles) and how long it takes; each mark pops as
 *  the line reaches it. */
const WAVE_AT = 1100;
const WAVE_MS = 1000;
const RUNNER_AT = `${(WAVE_AT + WAVE_MS + 300) / 1000}s`;

// iOS keeps Safari and the home-screen app in separate storage, so onboarding done in a Safari tab
// would be invisible to the installed app. The block asks first; it never blocks.
const needsHomeScreen = () => isIOS() && !isStandalone() && !isNative();

/** O1 Chào (#/onboarding), incl. the iOS add-to-home-screen block. SPEC §4 O1. */
export function Welcome() {
  const t = vi.onboarding.welcome;
  const nav = useNav();
  const stepTo = useStepTo();
  const [showIos, setShowIos] = useState(needsHomeScreen);
  const [openingDemo, setOpeningDemo] = useState(false);
  const footerRef = useRef<HTMLDivElement>(null);
  const restoreFocus = useRef(false);

  // "Tôi vẫn dùng trong Safari" unmounts itself; hand focus to the primary that replaces it.
  useEffect(() => {
    if (showIos || !restoreFocus.current) return;
    restoreFocus.current = false;
    footerRef.current?.querySelector<HTMLButtonElement>('button')?.focus();
  }, [showIos]);

  const start = () => {
    apply(createBookends, {});
    stepTo('list');
  };

  const stayInSafari = () => {
    restoreFocus.current = true;
    setShowIos(false);
  };

  const openDemo = async () => {
    if (openingDemo) return;
    setOpeningDemo(true);
    try {
      await switchProfile('demo');
      nav.go(paths.today, { replace: true });
    } finally {
      setOpeningDemo(false);
    }
  };

  const footer = (
    <div ref={footerRef} className={s.actions}>
      {showIos ? (
        <Button variant="text" onClick={stayInSafari}>
          {t.iosStay}
        </Button>
      ) : (
        <Button variant="primary" onClick={start}>
          {t.start}
        </Button>
      )}
      <Button variant="text" onClick={() => nav.go(paths.importFlow)}>
        {t.restore}
      </Button>
      <Button variant="text" onClick={() => void openDemo()} aria-busy={openingDemo || undefined}>
        {t.demo}
      </Button>
    </div>
  );

  return (
    <Screen title={t.title} titleSize="question" focusTitle art={<DawnArt />} footer={footer}>
      <p className={s.body}>{t.body}</p>
      <div className={s.path} style={{ '--wave-at': `${WAVE_AT}ms`, '--wave-ms': `${WAVE_MS}ms` } as CSSProperties}>
        <svg className={s.wave} viewBox="0 0 200 34" aria-hidden="true" focusable="false">
          <path d={WAVE} />
          {/* Once all three are out, a light runs along the line, through the middle mark; it shows only
              from then (the motion moves it from 0,0). */}
          <circle className={s.runner} r="3" opacity="0">
            <set attributeName="opacity" to="1" begin={RUNNER_AT} />
            <animateMotion
              path={WAVE}
              begin={RUNNER_AT}
              dur="4s"
              keyPoints="0;1;1"
              keyTimes="0;0.75;1"
              calcMode="linear"
              repeatCount="indefinite"
            />
          </circle>
        </svg>
        <ol className={s.pathSteps} aria-label={t.pathLabel}>
          {t.path.map((step, i, all) => (
            <li
              key={step}
              className={s.pathStep}
              style={{ '--at': `${WAVE_AT + (WAVE_MS * i) / (all.length - 1)}ms` } as CSSProperties}
            >
              <span className={s.pathMark} aria-hidden="true">
                <Icon name={PATH_ICONS[i] ?? 'clock'} size={18} />
              </span>
              {step}
            </li>
          ))}
        </ol>
      </div>
      {showIos && (
        <div className={s.ios}>
          <p className={s.body}>{t.iosIntro}</p>
          <ol className={s.steps}>
            {t.iosSteps.map((step) => (
              <li key={step}>{step}</li>
            ))}
          </ol>
        </div>
      )}
    </Screen>
  );
}
