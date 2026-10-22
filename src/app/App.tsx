import { useEffect, useState } from 'react';
import { Redirect, Route, Router, Switch, useLocation, useRoute } from 'wouter';
import { useHashLocation } from 'wouter/use-hash-location';
import { vi } from '../copy/vi';
import type { OnboardingStep } from '../domain/types';
import { AboutCard } from '../features/about/AboutCard';
import { AboutList } from '../features/about/AboutList';
import { HabitEdit } from '../features/habit/HabitEdit';
import { IdentitiesScreen } from '../features/identities/IdentitiesScreen';
import { IdentityDetail } from '../features/identities/IdentityDetail';
import { IdentityStep } from '../features/onboarding/IdentityStep';
import { ListPass } from '../features/onboarding/ListPass';
import { RatePass } from '../features/onboarding/RatePass';
import { Summary } from '../features/onboarding/Summary';
import { Welcome } from '../features/onboarding/Welcome';
import { ImportFlow } from '../features/settings/ImportFlow';
import { SettingsScreen } from '../features/settings/SettingsScreen';
import { TodayScreen } from '../features/today/TodayScreen';
import { Wizard } from '../features/wizard/Wizard';
import { applyTheme } from '../platform/env';
import { writeThemeHint } from '../platform/kv';
import { useAppStore } from '../store/appStore';
import { ErrorBoundary } from '../ui/ErrorBoundary';
import { AppShell } from './AppShell';
import { paths } from './routes';
import { LoadingLine, ReadOnlyScreen, RecoveryScreen } from './StatusScreens';

export function App() {
  return (
    <Router hook={useHashLocation}>
      <Gate />
    </Router>
  );
}

function Gate() {
  const status = useAppStore((s) => s.status);
  const theme = useAppStore((s) => s.data.settings.theme);
  const [slow, setSlow] = useState(false);

  useEffect(() => {
    // Only a loaded document knows the user's choice. While loading, and on the recovery and read-only
    // screens, `theme` can be emptyData's 'system': main.tsx already applied the stored hint, and
    // replacing it here would flash the other theme.
    if (status !== 'ready') return;
    applyTheme(theme);
    writeThemeHint(theme);
  }, [theme, status]);
  useEffect(() => {
    if (status !== 'loading') return;
    const t = setTimeout(() => setSlow(true), 1000);
    return () => clearTimeout(t);
  }, [status]);

  // No loading screen: only the body background until hydrate finishes (SPEC §4 global rules).
  if (status === 'loading') return slow ? <LoadingLine text={vi.common.loadingSlow} /> : null;
  if (status === 'recovery') return <RecoveryScreen />;
  if (status === 'readOnly') return <ReadOnlyScreen />;
  return (
    <ErrorBoundary>
      <AppShell>
        <Routes />
      </AppShell>
    </ErrorBoundary>
  );
}

const STEP_ROUTE: Record<OnboardingStep, string> = {
  welcome: paths.onboarding.welcome,
  list: paths.onboarding.list,
  identity: paths.onboarding.identity,
  rate: paths.onboarding.rate,
  summary: paths.onboarding.summary,
  done: paths.today,
};

function Routes() {
  const step = useAppStore((s) => s.data.progress.onboardingStep);
  const [location] = useLocation();
  const [isEntry, entry] = useRoute<{ id: string }>('/entry/:id');
  const [isHabit, habit] = useRoute<{ id: string }>('/habit/:id');

  if (step !== 'done') {
    // Before onboarding is done, only the current step, the import flow and the method cards are reachable.
    const free = location === paths.importFlow || location.startsWith(paths.about);
    if (!free && location !== STEP_ROUTE[step]) return <Redirect to={STEP_ROUTE[step]} replace />;
  } else if (location.startsWith('/onboarding')) {
    return <Redirect to={paths.today} replace />;
  }

  // '/', '/entry/:id', '/habit/:id' and '/suggest' share one TodayScreen instance, so opening a
  // sheet keeps the scroll.
  if (location === paths.today || location === paths.suggest || isEntry || isHabit) {
    const sheet = isEntry
      ? { kind: 'entry' as const, id: entry.id }
      : isHabit
        ? { kind: 'habit' as const, id: habit.id }
        : location === paths.suggest
          ? { kind: 'suggest' as const }
          : undefined;
    return <TodayScreen sheet={sheet} />;
  }

  return (
    <Switch>
      <Route path={paths.onboarding.welcome} component={Welcome} />
      <Route path={paths.onboarding.list}>{() => <ListPass mode="onboarding" />}</Route>
      <Route path={paths.onboarding.identity} component={IdentityStep} />
      <Route path={paths.onboarding.rate}>{() => <RatePass mode="onboarding" />}</Route>
      <Route path={paths.onboarding.summary} component={Summary} />
      <Route path="/habit/:id/edit">{(p: { id: string }) => <HabitEdit id={p.id} />}</Route>
      <Route path="/new/:step">{(p: { step: string }) => <Wizard step={p.step} />}</Route>
      <Route path={paths.identities} component={IdentitiesScreen} />
      <Route path="/identities/:id">{(p: { id: string }) => <IdentityDetail id={p.id} />}</Route>
      <Route path={paths.settings} component={SettingsScreen} />
      <Route path={paths.importFlow} component={ImportFlow} />
      <Route path={paths.editDay}>{() => <ListPass mode="editDay" />}</Route>
      <Route path={paths.editDayRate}>{() => <RatePass mode="editDay" />}</Route>
      <Route path={paths.about} component={AboutList} />
      <Route path="/about/:card">{(p: { card: string }) => <AboutCard slug={p.card} />}</Route>
      <Route>
        <Redirect to={paths.today} replace />
      </Route>
    </Switch>
  );
}
