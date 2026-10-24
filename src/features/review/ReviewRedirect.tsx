import { useEffect, useRef, useState } from 'react';
import { depthNow, useNav } from '../../app/routes';
import { useData, useToday } from '../../store/selectors';
import { showToast } from '../../store/uiStore';
import { reviewIndexRedirect } from './guards';

/** #/review (SPEC §14.2): redirect only, checked once on mount, always with replace. To the current
 *  review week when canOpenReview holds (guards.reviewIndexRedirect), else to Bản thân with the
 *  vi.review.notYet toast.
 *
 *  Whoever pushed #/review (the About card's tool) is R1's opener, one entry down: R1 gets that depth
 *  as reviewBase, so a re-run started from it ends there too. */
export function ReviewRedirect() {
  const { go } = useNav();
  const data = useData();
  const { today } = useToday();
  const [target] = useState(() => reviewIndexRedirect(data, today));
  // StrictMode runs the effect twice on mount: one toast, one redirect.
  const done = useRef(false);

  useEffect(() => {
    if (done.current) return;
    done.current = true;
    if (target.toast !== undefined) {
      showToast({ text: target.toast, tone: 'info' });
      go(target.to, { replace: true });
    } else {
      // A deep link (depth 0) has no opener below it, so R1 gets no reviewBase.
      const depth = depthNow();
      go(target.to, { replace: true, state: depth > 0 ? { reviewBase: depth - 1 } : {} });
    }
  }, [target, go]);

  return null;
}
