import { useEffect, useState } from 'react';
import { Redirect, Route, Router, Switch, useLocation, useRoute } from 'wouter';
import { useHashLocation } from 'wouter/use-hash-location';
import { vi } from '../copy/vi';
import type { OnboardingStep } from '../domain/types';
import { AboutCard } from '../features/about/AboutCard';
import { AboutList } from '../features/about/AboutList';
import { BreakWizard } from '../features/break/BreakWizard';
import { ContractCard } from '../features/break/ContractCard';
import { PickScreen } from '../features/break/PickScreen';
import { PlanEdit } from '../features/break/PlanEdit';
import { PlanReflect } from '../features/break/PlanReflect';
import { HabitEdit } from '../features/habit/HabitEdit';
import { IdentitiesScreen } from '../features/identities/IdentitiesScreen';
import { IdentityDetail } from '../features/identities/IdentityDetail';
import { IdentityStep } from '../features/onboarding/IdentityStep';
import { ListPass } from '../features/onboarding/ListPass';
import { RatePass } from '../features/onboarding/RatePass';
import { Summary } from '../features/onboarding/Summary';
import { Welcome } from '../features/onboarding/Welcome';
import { ReviewRedirect } from '../features/review/ReviewRedirect';
import { WeeklyReview } from '../features/review/WeeklyReview';
import { RunDiffScreen } from '../features/scorecard/RunDiff';
import { ImportFlow } from '../features/settings/ImportFlow';
import { ReminderScreen } from '../features/settings/ReminderScreen';
import { SettingsScreen } from '../features/settings/SettingsScreen';
import { HomeScreen } from '../features/home/HomeScreen';
import type { TodaySheet } from '../features/today/DaySheets';
import { TodayScreen } from '../features/today/TodayScreen';
import { Wizard } from '../features/wizard/Wizard';
import { applyTheme } from '../platform/env';
import { writeThemeHint } from '../platform/kv';
import { useAppStore } from '../store/appStore';
import { setDayBase, useUIStore } from '../store/uiStore';
import { ErrorBoundary } from '../ui/ErrorBoundary';
import { AppShell } from './AppShell';
import { isEntryPage, isHabitPage, isPlanPage, paths } from './routes';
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
  // AppShell catches a failed screen itself and keeps the tab bar. This boundary only catches the
  // shell's own parts (tab bar, toast and confirm hosts), which would otherwise leave a blank page.
  return (
    <ErrorBoundary outsideShell>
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
  const [isEntryMain, entryMain] = useRoute<{ id: string }>('/entry/:id');
  const [isEntrySub, entrySub] = useRoute<{ id: string; page: string }>('/entry/:id/:page');
  const entryId = isEntryMain ? entryMain.id : isEntrySub && isEntryPage(entrySub.page) ? entrySub.id : undefined;
  const [isHabit, habit] = useRoute<{ id: string }>('/habit/:id');
  const [isHabitSub, habitSub] = useRoute<{ id: string; page: string }>('/habit/:id/:page');
  // '/habit/:id/edit' is its own screen; the other pages stay inside the habit sheet.
  const habitId = isHabit ? habit.id : isHabitSub && isHabitPage(habitSub.page) ? habitSub.id : undefined;
  const [isPlan, plan] = useRoute<{ id: string }>('/break/:id');
  const [isPlanSub, planSub] = useRoute<{ id: string; page: string }>('/break/:id/:page');
  // '/break/pick' is the B0 screen, not a plan sheet; '/break/:id/reflect' and '/contract' are screens.
  const planId = isPlan && plan.id !== 'pick' ? plan.id : isPlanSub && isPlanPage(planSub.page) ? planSub.id : undefined;
  const isPlanSheet = planId !== undefined;
  // A sheet opens over the one of Hôm nay and Cả ngày that was last on screen.
  const lastBase = useUIStore((s) => s.dayBase);
  const base = location === paths.home ? 'home' : location === paths.today || location === paths.suggest ? 'today' : lastBase;
  useEffect(() => setDayBase(base), [base]);

  if (step !== 'done') {
    // Before onboarding is done, only Hôm nay (which leads to the current step, or to the buddy), Bản thân, Cài
    // đặt, that step, the import flow and the method cards are reachable.
    const free =
      location === paths.home ||
      location === paths.identities ||
      location === paths.settings ||
      location === paths.importFlow ||
      location.startsWith(paths.about);
    if (!free && location !== STEP_ROUTE[step]) return <Redirect to={STEP_ROUTE[step]} replace />;
  } else if (location.startsWith('/onboarding')) {
    return <Redirect to={paths.today} replace />;
  }

  // '/', '/day', '/entry/:id', '/habit/:id' (each with its pages), '/break/:id' and '/suggest' share one instance of
  // Hôm nay or of Cả ngày, so opening a sheet keeps the scroll.
  if (location === paths.home || location === paths.today || location === paths.suggest || entryId !== undefined || habitId !== undefined || isPlanSheet) {
    const sheet: TodaySheet | undefined =
      entryId !== undefined
        ? { kind: 'entry', id: entryId }
        : habitId !== undefined
          ? { kind: 'habit', id: habitId }
          : isPlanSheet
            ? { kind: 'break', id: planId }
            : location === paths.suggest
              ? { kind: 'suggest' }
              : undefined;
    return base === 'home' ? <HomeScreen sheet={sheet} /> : <TodayScreen sheet={sheet} />;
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
      <Route path={paths.breakPick} component={PickScreen} />
      <Route path="/break/new/:entryId/:step">
        {(p: { entryId: string; step: string }) => <BreakWizard entryId={p.entryId} step={p.step} />}
      </Route>
      <Route path="/break/:id/edit/:part">{(p: { id: string; part: string }) => <PlanEdit id={p.id} part={p.part} />}</Route>
      <Route path="/break/:id/reflect">{(p: { id: string }) => <PlanReflect id={p.id} />}</Route>
      <Route path="/break/:id/contract">{(p: { id: string }) => <ContractCard id={p.id} />}</Route>
      <Route path={paths.identities} component={IdentitiesScreen} />
      <Route path="/identities/:id">{(p: { id: string }) => <IdentityDetail id={p.id} />}</Route>
      <Route path={paths.settings} component={SettingsScreen} />
      <Route path={paths.importFlow} component={ImportFlow} />
      <Route path={paths.reminder} component={ReminderScreen} />
      <Route path={paths.editDay}>{() => <ListPass mode="editDay" />}</Route>
      <Route path={paths.editDayRate}>{() => <RatePass mode="editDay" />}</Route>
      <Route path={paths.about} component={AboutList} />
      <Route path="/about/:card">{(p: { card: string }) => <AboutCard slug={p.card} />}</Route>
      <Route path={paths.review} component={ReviewRedirect} />
      <Route path="/review/:week">{(p: { week: string }) => <WeeklyReview week={p.week} />}</Route>
      <Route path={paths.rerun}>{() => <ListPass mode="rerun" />}</Route>
      <Route path={paths.rerunRate}>{() => <RatePass mode="rerun" />}</Route>
      <Route path="/scorecard/runs/:id">{(p: { id: string }) => <RunDiffScreen id={p.id} />}</Route>
      <Route>
        <Redirect to={paths.home} replace />
      </Route>
    </Switch>
  );
}
