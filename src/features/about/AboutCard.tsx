import { Redirect } from 'wouter';
import { navState, paths, useNav } from '../../app/routes';
import { vi } from '../../copy/vi';
import { canOpenReview, reviewWeek } from '../../domain/review';
import { useData, useToday } from '../../store/selectors';
import { Button } from '../../ui/Button';
import { Screen, StepHeader } from '../../ui/Layout';
import { useOpenReview } from '../review/start';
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
  const openReview = useOpenReview();
  const data = useData();
  const { today } = useToday();
  // Before onboarding is done only the cards are reachable, so a card's tool would bounce back.
  const onboarded = data.progress.onboardingStep === 'done';
  const planned = onboarded ? CARD_TOOL[slug] : undefined;
  // The review tool follows the same gate as #/review: before any week is reviewable it would only
  // land on Bản thân with the notYet toast (SPEC §14.2 First week). Only nhin-lai asks.
  const week = planned === 'review' ? reviewWeek(today) : undefined;
  const tool = week !== undefined && !canOpenReview(data, week, today) ? undefined : planned;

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
      case 'review':
        if (week === undefined) return;
        // Reached from that R1's own "Vì sao nên nhìn lại?": it is one step back. Pushing it again
        // would stack a second R1 whose Xong returns to this card.
        if (navState().fromReview === week) nav.back(paths.reviewWeek(week));
        // Otherwise straight to the week #/review would pick, through the one R1 opener, so the
        // history contract (reviewBase) holds as from Ngày or Bản thân.
        else openReview(week);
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
