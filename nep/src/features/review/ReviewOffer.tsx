import { vi } from '../../copy/vi';
import { dismissWeeklyReview } from '../../domain/commands';
import type { Minute } from '../../domain/types';
import { apply } from '../../store/appStore';
import { useReviewOffer } from '../../store/selectors';
import { showToast } from '../../store/uiStore';
import { Banner } from '../../ui/Layout';
import { attempt } from '../habit/actions';
import { useOpenReview } from './start';

const r = vi.review;

export interface ReviewOfferProps {
  /** TodayScreen's minute clock (the one behind the now line): the Sunday offer starts at 17:00. */
  nowMin: Minute;
  /** Runs after "Để sau" has dismissed the week: the offer unmounts with the focused button, so
   *  TodayScreen moves focus to "Thêm thói quen mới". */
  onLater?: () => void;
}

/** The Ngày foot offer (SPEC §14.2, §14.4 T1): a neutral, not-live Banner between "Thêm thói quen mới"
 *  and the backup reminder, shown only while useReviewOffer(nowMin) is set (Sunday from 17:00 and all
 *  of Monday, for a reviewable week that is neither saved nor dismissed). Offered, never pushed: no
 *  badge, dot or tab mark goes with it. */
export function ReviewOffer({ nowMin, onLater }: ReviewOfferProps) {
  const offer = useReviewOffer(nowMin);
  const openReview = useOpenReview();
  if (!offer) return null;

  const later = () => {
    if (attempt(() => apply(dismissWeeklyReview, { week: offer.week })) === undefined) return;
    showToast({ text: r.offerLaterToast, tone: 'info' });
    onLater?.();
  };

  return (
    <Banner
      text={offer.sunday ? r.offerSunday : r.offer}
      actions={[
        { label: r.offerOpen, onClick: () => openReview(offer.week) },
        // The backup reminder right below has its own "Để sau".
        { label: r.offerLater, ariaLabel: r.offerLaterName, onClick: later },
      ]}
    />
  );
}
