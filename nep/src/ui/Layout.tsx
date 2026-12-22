import { useEffect, useLayoutEffect, useMemo, useRef, type ReactNode, type Ref } from 'react';
import { vi } from '../copy/vi';
import { Button } from './Button';
import { cx, mergeRefs } from './cx';
import { reportFooterHeight } from './footerInset';
import { Icon } from './Icon';
import styles from './Layout.module.css';

/** A full screen in the content area: optional header slot, one <h1> (tabIndex -1, focused on
 *  mount when focusTitle), body, optional pinned footer (wrapped in PinnedFooter). The title is not
 *  refocused when its text changes (e.g. after saving a renamed identity): only when `focusKey`
 *  changes, for a screen instance that is reused for another item. Wizard steps remount, so each
 *  step's title takes focus without it. */
export interface ScreenProps {
  title: string;
  /** Visually hidden h1 (still announced). */
  hideTitle?: boolean;
  /** Line under the title, Phụ size. */
  lead?: ReactNode;
  header?: ReactNode;
  /** A drawing above the title (the onboarding steps). Decorative: it carries no text. */
  art?: ReactNode;
  footer?: ReactNode;
  focusTitle?: boolean;
  /** With focusTitle: focus the title again whenever this changes (e.g. the route's id). */
  focusKey?: string | number;
  /** A page under the tabs: the whole width, its title only announced (the tab shows it). */
  wide?: boolean;
  titleRef?: Ref<HTMLHeadingElement>;
  /** Title style: 'question' 20/28 (onboarding, wizard) or 'title' 16/24 (default). */
  titleSize?: 'question' | 'title';
  /** Passed to PinnedFooter `sticky` (default true): false while a field has focus on a screen with
   *  several inputs, so the pinned layer and the keyboard do not cover two of them (R1 notes). */
  footerSticky?: boolean;
  children?: ReactNode;
}
export function Screen({
  title,
  hideTitle,
  lead,
  header,
  art,
  footer,
  focusTitle,
  focusKey,
  wide,
  titleRef,
  titleSize = 'title',
  footerSticky = true,
  children,
}: ScreenProps) {
  const ownRef = useRef<HTMLHeadingElement | null>(null);
  const setTitleRef = useMemo(() => mergeRefs(ownRef, titleRef), [titleRef]);

  useEffect(() => {
    if (focusTitle) ownRef.current?.focus({ preventScroll: true });
  }, [focusTitle, focusKey]);

  return (
    <div className={cx(styles.screen, wide && styles.wide, Boolean(art) && styles.withArt, !footer && styles.noFooter)}>
      {header && <div className={styles.header}>{header}</div>}
      {art && <div className={styles.art}>{art}</div>}
      <h1
        ref={setTitleRef}
        tabIndex={-1}
        className={cx(
          styles.title,
          titleSize === 'question' ? styles.question : styles.titleSize,
          (hideTitle || wide) && 'visually-hidden',
        )}
      >
        {title}
      </h1>
      {lead && <div className={styles.lead}>{lead}</div>}
      <div className={styles.body}>{children}</div>
      {footer && <PinnedFooter sticky={footerSticky}>{footer}</PinnedFooter>}
    </div>
  );
}

/** The panel's page header with the page's name, for a page with nothing else to put in it. */
export function PageName({ children }: { children: string }) {
  return (
    <p className={styles.pageName} aria-hidden="true">
      {children}
    </p>
  );
}

/** Wizard/onboarding header: "‹ Quay lại", a progress bar labelled "Bước i trên n", optional right action.
 *  `numbered` draws the steps as numbered marks on a dotted line instead (onboarding, matching the
 *  three parts listed on O1): done ones tinted, the current one filled, the last one leaf green. */
export interface StepHeaderProps {
  step?: number;
  total?: number;
  numbered?: boolean;
  onBack?: () => void;
  backLabel?: string;
  right?: { label: string; onClick: () => void };
}
export function StepHeader({ step, total, numbered, onBack, backLabel, right }: StepHeaderProps) {
  const progress =
    step !== undefined && total !== undefined && total > 0
      ? { step: Math.min(Math.max(step, 1), total), total }
      : null;
  return (
    <div className={styles.stepHeader}>
      {onBack && (
        <button type="button" className={cx(styles.headerButton, styles.back)} onClick={onBack}>
          <Icon name="back" size={20} />
          <span>{backLabel ?? vi.common.back}</span>
        </button>
      )}
      {progress ? (
        <div
          role="progressbar"
          aria-label={vi.common.stepOf(progress.step, progress.total)}
          aria-valuemin={0}
          aria-valuemax={progress.total}
          aria-valuenow={progress.step}
          aria-valuetext={vi.common.stepOf(progress.step, progress.total)}
          className={cx(styles.progress, numbered && styles.numbers)}
        >
          {Array.from({ length: progress.total }, (_, i) =>
            numbered ? (
              <span key={i} className={styles.numberStep}>
                {i > 0 && <span className={styles.numberLine} />}
                <span
                  className={cx(
                    styles.number,
                    i + 1 < progress.step && styles.numberDone,
                    i + 1 === progress.step && styles.numberNow,
                    i === progress.total - 1 && styles.numberLast,
                  )}
                >
                  {i + 1}
                </span>
              </span>
            ) : (
              <span key={i} className={cx(styles.segment, i < progress.step && styles.segmentDone)} />
            ),
          )}
        </div>
      ) : (
        <span className={styles.spacer} />
      )}
      {right && (
        <button type="button" className={cx(styles.headerButton, styles.right)} onClick={right.onClick}>
          {right.label}
        </button>
      )}
    </div>
  );
}

/** position: sticky; bottom: 0 footer above the keyboard and safe area, Giấy background.
 *  Children stack with an 8px gap (primary, then text buttons). Reports its height so a toast
 *  sits above it instead of over its input or primary button. `sticky={false}` lets it scroll with
 *  the page for a while (e.g. while the keyboard leaves no room for a pinned layer). */
export function PinnedFooter({ children, sticky = true }: { children: ReactNode; sticky?: boolean }) {
  const ref = useRef<HTMLDivElement>(null);
  useLayoutEffect(() => {
    const el = ref.current;
    if (!el) return;
    const key = Symbol('footer');
    const measure = () => reportFooterHeight(key, el.getBoundingClientRect().height);
    measure();
    const observer = typeof ResizeObserver === 'undefined' ? null : new ResizeObserver(measure);
    observer?.observe(el);
    return () => {
      observer?.disconnect();
      reportFooterHeight(key, null);
    };
  }, []);
  return (
    <div ref={ref} className={cx(styles.footer, !sticky && styles.footerStatic)}>
      {children}
    </div>
  );
}

/** 48px+ full-width list row button: label, optional sub line, optional chevron "›", dimmed variant. */
export interface RowButtonProps {
  label: ReactNode;
  sub?: ReactNode;
  onClick: () => void;
  chevron?: boolean;
  dim?: boolean;
  /** Accessible name override. */
  ariaLabel?: string;
  /** An 18px drawing shown in a 32px Trang tile before the text, as on a sheet's page items. */
  icon?: ReactNode;
  /** A card of its own (Thẻ fill, 12px corners, 64px+) with a Mực tím chevron: the screen's main choice. */
  card?: boolean;
}
export function RowButton({ label, sub, onClick, chevron, dim, ariaLabel, icon, card }: RowButtonProps) {
  return (
    <button
      type="button"
      className={cx(styles.row, card && styles.card, dim && styles.dim)}
      onClick={onClick}
      aria-label={ariaLabel}
    >
      {icon && <span className={styles.rowIcon}>{icon}</span>}
      <span className={styles.rowText}>
        <span className={styles.rowLabel}>{label}</span>
        {/* Keeps label and sub apart in the accessible name; a flex container drops this text node from layout. */}
        {sub && ' '}
        {sub && <span className={styles.rowSub}>{sub}</span>}
      </span>
      {chevron && (
        <span className={styles.chevron}>
          <Icon name="chevron" size={20} />
        </span>
      )}
    </button>
  );
}

/** Mục heading (17/24 600) for a group inside a screen. */
export function SectionHeading({ children, id }: { children: ReactNode; id?: string }) {
  return (
    <h2 id={id} className={styles.section}>
      {children}
    </h2>
  );
}

/** Persistent inline notice without a box: text plus up to 2 text/secondary actions. tone 'amber' uses
 *  --color-amber-* (missed-twice only). Actions default to secondary (first) then text; `live`
 *  announces the notice when it appears (e.g. the save-error warning). */
export interface BannerAction {
  label: string;
  onClick: () => void;
  variant?: 'secondary' | 'text';
  /** Accessible name when the visible label is shared with another action on screen
   *  ("Để sau, nhìn lại tuần" for the review offer's "Để sau"). */
  ariaLabel?: string;
}
export interface BannerProps {
  text: ReactNode;
  actions?: readonly BannerAction[];
  tone?: 'neutral' | 'amber';
  live?: boolean;
}
export function Banner({ text, actions, tone = 'neutral', live }: BannerProps) {
  return (
    <div className={cx(styles.banner, tone === 'amber' && styles.amber)} role={live ? 'status' : undefined}>
      <div className={styles.bannerText}>{text}</div>
      {actions && actions.length > 0 && (
        <div className={styles.bannerActions}>
          {actions.slice(0, 2).map((a, i) => (
            <Button
              key={a.label}
              variant={a.variant ?? (i === 0 ? 'secondary' : 'text')}
              size="sm"
              aria-label={a.ariaLabel}
              onClick={a.onClick}
            >
              {a.label}
            </Button>
          ))}
        </div>
      )}
    </div>
  );
}

/** Quiet text plus an optional secondary action. */
export function EmptyState({ text, action }: { text: string; action?: { label: string; onClick: () => void } }) {
  return (
    <div className={styles.empty}>
      <p className={styles.emptyText}>{text}</p>
      {action && (
        <Button variant="secondary" onClick={action.onClick}>
          {action.label}
        </Button>
      )}
    </div>
  );
}

export function VisuallyHidden({ children }: { children: ReactNode }) {
  return <span className="visually-hidden">{children}</span>;
}
