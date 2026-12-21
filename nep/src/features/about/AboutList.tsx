import { paths, useNav } from '../../app/routes';
import { vi } from '../../copy/vi';
import { useProgress } from '../../store/selectors';
import { Icon } from '../../ui/Icon';
import { Screen, StepHeader } from '../../ui/Layout';
import { AppLink } from '../identities/AppLink';
import s from './About.module.css';
import { CARD_SLUGS, cardTitle } from './cards';

/** A Về phương pháp (#/about). SPEC §4 A. Reachable before onboarding is done, so "back" falls
 *  back to wherever the user can be. */
export function AboutList() {
  const nav = useNav();
  const onboarded = useProgress().onboardingStep === 'done';
  const header = <StepHeader onBack={() => nav.back(onboarded ? paths.settings : paths.onboarding.welcome)} />;

  return (
    <Screen title={vi.about.title} focusTitle header={header}>
      <ul className={s.list}>
        {CARD_SLUGS.map((slug) => (
          <li key={slug}>
            <AppLink to={paths.aboutCard(slug)} className={s.row}>
              <span className={s.rowLabel}>{cardTitle(slug)}</span>
              <span className={s.chevron}>
                <Icon name="chevron" size={20} />
              </span>
            </AppLink>
          </li>
        ))}
      </ul>
      <p className={s.credit}>{vi.about.credit}</p>
    </Screen>
  );
}
