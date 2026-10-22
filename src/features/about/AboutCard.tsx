import { Redirect } from 'wouter';
import { paths, useNav } from '../../app/routes';
import { vi } from '../../copy/vi';
import { useProgress } from '../../store/selectors';
import { Button } from '../../ui/Button';
import { Screen, StepHeader } from '../../ui/Layout';
import { useStartHabit } from '../wizard/start';
import s from './About.module.css';
import { CARD_TOOL, cardBody, cardTitle, isCardSlug, type CardSlug } from './cards';

/** A1 one card (#/about/:card). SPEC §4 A. Unknown slug -> the card list. */
export function AboutCard({ slug }: { slug: string }) {
  if (!isCardSlug(slug)) return <Redirect to={paths.about} replace />;
  return <CardView key={slug} slug={slug} />;
}

function CardView({ slug }: { slug: CardSlug }) {
  const nav = useNav();
  const startHabit = useStartHabit();
  // Before onboarding is done only the cards are reachable, so a card's tool would bounce back.
  const onboarded = useProgress().onboardingStep === 'done';
  const tool = onboarded ? CARD_TOOL[slug] : undefined;

  const openTool = () => {
    switch (tool) {
      case 'editDay':
        nav.go(paths.editDay);
        return;
      case 'identities':
        nav.go(paths.identities);
        return;
      case 'newHabit':
        startHabit({});
        return;
      case 'breakPick':
        nav.go(paths.breakPick);
        return;
      case undefined:
        return;
    }
  };

  return (
    <Screen title={cardTitle(slug)} focusTitle header={<StepHeader onBack={() => nav.back(paths.about)} />}>
      <p className={s.body}>{cardBody(slug)}</p>
      {tool && (
        <div className={s.tool}>
          <Button variant="secondary" onClick={openTool}>
            {vi.about.tools[tool]}
          </Button>
        </div>
      )}
    </Screen>
  );
}
