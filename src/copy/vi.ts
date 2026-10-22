// Every UI string, grouped by area. Components read `vi.<area>.<key>`.
import { about } from './vi/about';
import { breakPlan } from './vi/breakPlan';
import { common } from './vi/common';
import { habit } from './vi/habit';
import { identities } from './vi/identities';
import { onboarding } from './vi/onboarding';
import { settings } from './vi/settings';
import { status } from './vi/status';
import { today } from './vi/today';
import { wizard } from './vi/wizard';

export const vi = { common, onboarding, today, wizard, habit, identities, settings, about, status, breakPlan } as const;
export type Copy = typeof vi;
