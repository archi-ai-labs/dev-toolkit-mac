import {
  useCallback,
  useEffect,
  useId,
  useLayoutEffect,
  useRef,
  useState,
  useSyncExternalStore,
  type FocusEvent,
  type ReactNode,
  type RefObject,
} from 'react';
import { createPortal } from 'react-dom';
import { vi } from '../copy/vi';
import { FEELS } from '../domain/feel';
import type { Feel } from '../domain/types';
import { playCue } from '../platform/sound';
import { useCheckInFeel, useSettings } from '../store/selectors';
import { closeConfirm, dismissToast, useUIStore, type Toast, type ToastChoices, type ToastTone } from '../store/uiStore';
import { Button } from './Button';
import { cx } from './cx';
import { Icon, type IconName } from './Icon';
import styles from './Overlay.module.css';

// ---------------------------------------------------------------------------------------------
// Toast slots. A modal <dialog> makes everything outside it inert and paints above it, so a toast
// raised while a sheet is open must live inside that sheet. Every open overlay registers a slot;
// ToastHost renders into the topmost one, else into its own slot in the shell.
//
// A slot is two empty containers: `live` (role=status) and `plain`. A toast is inserted into a live
// region once, where it is first shown. When an overlay opens or closes under it, it moves to the
// new slot's plain container: still visible and usable, but not announced a second time.

interface ToastSlot {
  live: HTMLElement;
  plain: HTMLElement;
}

const slots: ToastSlot[] = [];
const slotListeners = new Set<() => void>();

function registerToastSlot(slot: ToastSlot): () => void {
  slots.push(slot);
  slotListeners.forEach((l) => l());
  return () => {
    const i = slots.lastIndexOf(slot);
    if (i >= 0) slots.splice(i, 1);
    slotListeners.forEach((l) => l());
  };
}

function subscribeSlots(listener: () => void): () => void {
  slotListeners.add(listener);
  return () => slotListeners.delete(listener);
}

const topSlot = (): ToastSlot | null => slots[slots.length - 1] ?? null;

// ---------------------------------------------------------------------------------------------
// Shared modal behaviour for Sheet and Dialog.

interface ModalRefs {
  dialog: RefObject<HTMLDialogElement | null>;
  slot: RefObject<HTMLDivElement | null>;
  plainSlot: RefObject<HTMLDivElement | null>;
  fallbackFocus: RefObject<HTMLElement | null>;
  initialFocus?: RefObject<HTMLElement | null>;
  /** On close, when the opener has left the document: the element that takes focus instead. */
  returnFocus?: () => HTMLElement | null | undefined;
}

function focusInitial(dialog: HTMLDialogElement, refs: ModalRefs) {
  const target =
    refs.initialFocus?.current ??
    dialog.querySelector<HTMLElement>('[data-autofocus]') ??
    refs.fallbackFocus.current;
  target?.focus({ preventScroll: true });
}

/** showModal while `open`, close otherwise; Esc (cancel) and a forced native close call onClose;
 *  focus goes to `initialFocus`, else [data-autofocus], else `fallbackFocus`, and returns to the
 *  opener, else to `returnFocus()`. Only `open` drives showModal/close; the latest onClose and refs
 *  are read through a ref. */
function useModal(open: boolean, onClose: () => void, refs: ModalRefs) {
  const latest = useRef({ onClose, refs });
  useLayoutEffect(() => {
    latest.current = { onClose, refs };
  });

  useLayoutEffect(() => {
    const { refs: r } = latest.current;
    const dialog = r.dialog.current;
    if (!open || !dialog) return;
    const opener = document.activeElement instanceof HTMLElement ? document.activeElement : null;
    if (!dialog.open) dialog.showModal();
    focusInitial(dialog, r);
    const live = r.slot.current;
    const plain = r.plainSlot.current;
    const unregister = live && plain ? registerToastSlot({ live, plain }) : () => {};

    // The route or parent state owns visibility: Esc asks to close instead of closing.
    const onCancel = (e: Event) => {
      e.preventDefault();
      latest.current.onClose();
    };
    // Some browsers force-close after repeated cancels; keep the owner in sync. The close event is
    // queued, so one from an earlier close() (StrictMode re-runs this effect) can arrive after the
    // dialog was shown again: only a dialog that is actually closed reports it.
    const onNativeClose = () => {
      if (!dialog.open) latest.current.onClose();
    };
    dialog.addEventListener('cancel', onCancel);
    dialog.addEventListener('close', onNativeClose);

    return () => {
      dialog.removeEventListener('cancel', onCancel);
      dialog.removeEventListener('close', onNativeClose);
      unregister();
      if (dialog.open) dialog.close();
      // preventScroll: closing a sheet returns to the same scroll position. An opener the sheet's own
      // changes removed would leave focus on <body>, at the top of the page.
      const target = opener?.isConnected ? opener : latest.current.refs.returnFocus?.();
      target?.focus({ preventScroll: true });
    };
  }, [open]);
}

// ---------------------------------------------------------------------------------------------

/** Bottom sheet on a native <dialog> (showModal): max-height 90dvh, 20px top radius, Trang,
 *  --shadow-sheet, grabber, a close button at its top right; the button, Esc and a scrim tap call onClose. Focus returns to the opener, or to
 *  `returnFocus()` when the opener is no longer in the document.
 *  On open, focus goes to `initialFocus`, else an element with `data-autofocus`, else the title.
 *  Children render only while open. */
export interface SheetProps {
  open: boolean;
  onClose: () => void;
  /** Accessible name; rendered as the sheet's title unless hideTitle. */
  title: string;
  hideTitle?: boolean;
  /** 'title' 22/30 (default, entry sheet) or 'sentence' 20/30 500 (habit sheet plan sentence). */
  titleSize?: 'title' | 'sentence';
  initialFocus?: RefObject<HTMLElement | null>;
  /** Read on close; used only when the opener has left the document. */
  returnFocus?: () => HTMLElement | null | undefined;
  /** Rendered above the title: the way back on a page inside the sheet. */
  lead?: ReactNode;
  /** A Phụ line under the title, part of the header: when and where on the entry and habit sheets. */
  titleSub?: ReactNode;
  /** Shown before the title and its line on screen but read after them, so focus on the title comes
   *  first: the row's icon on the entry and habit sheets. */
  titleAside?: ReactNode;
  /** Names the page a sheet with several pages shows. A new page while open starts at the top with
   *  focus on its title, as a newly opened sheet does. */
  page?: string;
  children: ReactNode;
}
export function Sheet(props: SheetProps) {
  const { open, onClose, title, hideTitle, titleSize = 'title', initialFocus, returnFocus, lead, titleSub, titleAside, page } =
    props;
  const titleId = useId();
  const dialogRef = useRef<HTMLDialogElement>(null);
  const slotRef = useRef<HTMLDivElement>(null);
  const plainSlotRef = useRef<HTMLDivElement>(null);
  const titleRef = useRef<HTMLHeadingElement>(null);
  const panelRef = useRef<HTMLDivElement>(null);
  const scrollRef = useRef<HTMLDivElement>(null);
  const fallbackFocus = hideTitle ? panelRef : titleRef;
  useModal(open, onClose, {
    dialog: dialogRef,
    slot: slotRef,
    plainSlot: plainSlotRef,
    fallbackFocus,
    initialFocus,
    returnFocus,
  });

  const shownPage = useRef(page);
  useLayoutEffect(() => {
    if (shownPage.current === page) return;
    shownPage.current = page;
    if (!open) return;
    scrollRef.current?.scrollTo?.({ top: 0 });
    fallbackFocus.current?.focus({ preventScroll: true });
  }, [page, open, fallbackFocus]);

  const heading = (
    <h2
      ref={titleRef}
      id={titleId}
      tabIndex={-1}
      className={cx(styles.title, titleSize === 'sentence' ? styles.titleSentence : styles.titleLarge)}
    >
      {title}
    </h2>
  );

  return (
    <dialog
      ref={dialogRef}
      className={cx(styles.dialog, styles.sheetDialog)}
      aria-labelledby={hideTitle ? undefined : titleId}
      aria-label={hideTitle ? title : undefined}
    >
      <div className={styles.scrim} aria-hidden="true" onClick={onClose} />
      <div ref={panelRef} className={styles.sheet} tabIndex={-1}>
        {/* Outside the scroll, so it stays in reach on a long sheet. A home-screen app on iOS has no
            back swipe, and the scrim above a full sheet is a thin strip. */}
        <div className={styles.sheetTop}>
          <div className={styles.grabber} aria-hidden="true" />
          <button type="button" className={styles.sheetClose} aria-label={vi.common.close} onClick={onClose}>
            <Icon name="close" size={22} />
          </button>
        </div>
        <div ref={scrollRef} className={styles.sheetScroll}>
          {open && (
            <>
              {lead}
              {!hideTitle &&
                (titleSub === undefined && titleAside === undefined ? (
                  heading
                ) : (
                  <div className={styles.head}>
                    <div className={styles.headText}>
                      {heading}
                      {titleSub !== undefined && <div className={styles.titleSub}>{titleSub}</div>}
                    </div>
                    {titleAside !== undefined && <div className={styles.titleAside}>{titleAside}</div>}
                  </div>
                ))}
              {props.children}
            </>
          )}
        </div>
      </div>
      <div ref={slotRef} role="status" className={styles.toastSlot} />
      <div ref={plainSlotRef} className={styles.toastSlot} />
    </dialog>
  );
}

/** Centered confirm <dialog>. Never window.confirm. Actions render in order, first is primary unless
 *  variant given (the rest default to text buttons). An action does not close the dialog by itself:
 *  the owner changes `open`. Esc and a scrim tap call onClose. */
export interface DialogAction {
  label: string;
  onClick: () => void;
  variant?: 'primary' | 'secondary' | 'text';
}
export interface DialogProps {
  open: boolean;
  title: string;
  body?: ReactNode;
  actions: readonly DialogAction[];
  onClose: () => void;
  children?: ReactNode;
  initialFocus?: RefObject<HTMLElement | null>;
}
export function Dialog({ open, title, body, actions, onClose, children, initialFocus }: DialogProps) {
  const titleId = useId();
  const bodyId = useId();
  const dialogRef = useRef<HTMLDialogElement>(null);
  const slotRef = useRef<HTMLDivElement>(null);
  const plainSlotRef = useRef<HTMLDivElement>(null);
  const titleRef = useRef<HTMLHeadingElement>(null);
  useModal(open, onClose, {
    dialog: dialogRef,
    slot: slotRef,
    plainSlot: plainSlotRef,
    fallbackFocus: titleRef,
    initialFocus,
  });

  return (
    <dialog
      ref={dialogRef}
      className={cx(styles.dialog, styles.centerDialog)}
      aria-labelledby={titleId}
      aria-describedby={body ? bodyId : undefined}
    >
      <div className={styles.scrim} aria-hidden="true" onClick={onClose} />
      <div className={styles.confirm}>
        {open && (
          <>
            <h2 ref={titleRef} id={titleId} tabIndex={-1} className={cx(styles.title, styles.titleConfirm)}>
              {title}
            </h2>
            {body && (
              <div id={bodyId} className={styles.body}>
                {body}
              </div>
            )}
            {children && <div className={styles.extra}>{children}</div>}
            <div className={styles.actions}>
              {actions.map((a, i) => (
                <Button key={a.label} variant={a.variant ?? (i === 0 ? 'primary' : 'text')} block onClick={a.onClick}>
                  {a.label}
                </Button>
              ))}
            </div>
          </>
        )}
      </div>
      <div ref={slotRef} role="status" className={styles.toastSlot} />
      <div ref={plainSlotRef} className={styles.toastSlot} />
    </dialog>
  );
}

// ---------------------------------------------------------------------------------------------

type Hold = 'focus' | 'hover';
const RESUME_MIN_MS = 2000;

/** Auto-dismiss timer for the current toast, paused while it holds focus or the pointer. It runs once
 *  per toast id: the same toast updated in place (its Hoàn tác dropped) keeps its timer and holds. */
function useToastTimer(toast: Toast | null) {
  const timer = useRef<{
    id: number;
    remaining: number;
    startedAt: number;
    handle: ReturnType<typeof setTimeout> | undefined;
    holds: Set<Hold>;
  } | null>(null);

  const id = toast?.id;
  const durationMs = toast?.durationMs;
  useEffect(() => {
    if (id === undefined || durationMs === undefined) return;
    const t = {
      id,
      remaining: durationMs,
      startedAt: Date.now(),
      handle: setTimeout(() => dismissToast(id), durationMs),
      holds: new Set<Hold>(),
    };
    timer.current = t;
    return () => clearTimeout(t.handle);
  }, [id, durationMs]);

  const hold = useCallback((reason: Hold) => {
    const t = timer.current;
    if (!t) return;
    if (t.holds.size === 0) {
      clearTimeout(t.handle);
      t.handle = undefined;
      t.remaining -= Date.now() - t.startedAt;
    }
    t.holds.add(reason);
  }, []);

  const release = useCallback((reason?: Hold) => {
    const t = timer.current;
    if (!t || t.holds.size === 0) return;
    if (reason) t.holds.delete(reason);
    else t.holds.clear();
    if (t.holds.size > 0) return;
    t.remaining = Math.max(t.remaining, RESUME_MIN_MS);
    t.startedAt = Date.now();
    const id = t.id;
    t.handle = setTimeout(() => dismissToast(id), t.remaining);
  }, []);

  return { hold, release };
}

/** Renders useUIStore().toast: at the top, under the safe area (2026-10-24: at the bottom it sat on
 *  the tab bar and footers), coloured and marked by its tone, role=status, up to 2 action buttons,
 *  auto-dismiss after durationMs, sliding in over --dur-fill. Mounted once in AppShell.
 *  While a Sheet or Dialog is open the toast shows inside it, so it stays visible and usable. */
export function ToastHost() {
  const toast = useUIStore((s) => s.toast);
  const overlaySlot = useSyncExternalStore(subscribeSlots, topSlot, () => null);
  const ownLive = useRef<HTMLDivElement>(null);
  const ownPlain = useRef<HTMLDivElement>(null);
  const [ownSlot, setOwnSlot] = useState<ToastSlot | null>(null);
  const { hold, release } = useToastTimer(toast);
  const target = overlaySlot ?? ownSlot;

  useLayoutEffect(() => {
    const live = ownLive.current;
    const plain = ownPlain.current;
    if (live && plain) setOwnSlot((prev) => (prev?.live === live && prev.plain === plain ? prev : { live, plain }));
  }, []);

  // Moving between slots remounts the toast; a focus or hover it held is gone with it.
  useEffect(() => release(), [target, release]);

  const placement = usePlacement(toast, target);

  const lastFocused = useRef<Element | null>(null);
  useEffect(() => {
    const onFocusIn = (e: Event) => {
      lastFocused.current = e.target instanceof Element ? e.target : null;
    };
    document.addEventListener('focusin', onFocusIn);
    return () => document.removeEventListener('focusin', onFocusIn);
  }, []);
  // True when the element that had focus was removed (a deleted row, a closed sheet's button) and
  // focus fell back to <body>. Not when focus simply never moved (Safari does not focus clicked buttons).
  const focusWasLost = useCallback(() => {
    const active = document.activeElement;
    const last = lastFocused.current;
    return (active === null || active === document.body) && last !== null && !last.isConnected;
  }, []);

  return (
    <>
      <div ref={ownLive} role="status" className={styles.toastSlot} />
      <div ref={ownPlain} className={styles.toastSlot} />
      {toast && target && placement
        ? createPortal(
            <ToastView
              key={toast.id}
              toast={toast}
              hold={hold}
              release={release}
              focusWasLost={focusWasLost}
            />,
            placement.live ? target.live : target.plain,
          )
        : null}
    </>
  );
}

interface Placement {
  id: number;
  slot: ToastSlot;
  /** In the slot's live region (first placement), or its plain container (after a move). */
  live: boolean;
}

/** Where the current toast goes: the live region of the slot it is first shown in, then the plain
 *  container of every slot it moves to. A move in the same synchronous pass as the first placement
 *  (e.g. the toast and a sheet appear together) is still live, since nothing was announced yet. */
function usePlacement(toast: Toast | null, target: ToastSlot | null): Placement | null {
  const [placement, setPlacement] = useState<Placement | null>(null);
  const [settledId, setSettledId] = useState<number | null>(null);

  let current = placement;
  if (toast && target && (placement?.id !== toast.id || placement.slot !== target)) {
    const announced = placement?.id === toast.id && (!placement.live || settledId === toast.id);
    current = { id: toast.id, slot: target, live: !announced };
    setPlacement(current);
  }

  useLayoutEffect(() => {
    if (!current?.live) return;
    const id = current.id;
    let cancelled = false;
    queueMicrotask(() => {
      if (!cancelled) setSettledId(id);
    });
    return () => {
      cancelled = true;
    };
  }, [current]);

  return toast && current?.id === toast.id ? current : null;
}

const TONE_ICON: Record<ToastTone, IconName> = { success: 'check', error: 'alert', info: 'info' };

function ToastView(props: {
  toast: Toast;
  hold: (r: Hold) => void;
  release: (r?: Hold) => void;
  focusWasLost: () => boolean;
}) {
  const { toast, hold, release, focusWasLost } = props;
  const root = useRef<HTMLDivElement>(null);
  const firstAction = useRef<HTMLButtonElement>(null);
  const autoFocusing = useRef(false);
  /** The control inside the toast that last took focus, until focus leaves the toast. */
  const focusedInside = useRef<HTMLElement | null>(null);
  const actions = toast.actions?.slice(0, 2) ?? [];
  const { sound } = useSettings();
  const hasActions = actions.length > 0;
  const rated = useCheckInFeel(toast.choices);
  // The choices rate one check-in: once it is no longer done (undone, unmarked), they go.
  const choices = toast.choices && rated.done ? toast.choices : undefined;
  const hasControls = hasActions || choices !== undefined;

  // When the action that raised this toast removed the focused element, focus would restart at the
  // top of the page, far from "Hoàn tác". Hand it to the toast instead (the first action, else the
  // first choice). This focus is ours, not the user's, so it does not pause the timer.
  useLayoutEffect(() => {
    if (!hasControls || !focusWasLost()) return;
    autoFocusing.current = true;
    (firstAction.current ?? root.current?.querySelector('button'))?.focus({ preventScroll: true });
    autoFocusing.current = false;
    // Runs when the toast appears or moves to a new slot (both remount it); after that it only acts
    // when focus was lost again.
  }, [hasControls, focusWasLost]);

  // A focused control can go while the toast stays: Hoàn tác when its snapshot goes, the choices when
  // their check-in is no longer done. Focus would fall to <body>, and the focus hold would keep the
  // toast up for good: move focus to what is left, or let the timer run again.
  useLayoutEffect(() => {
    const last = focusedInside.current;
    if (!last || last.isConnected) return;
    focusedInside.current = null;
    const active = document.activeElement;
    if (active !== null && active !== document.body) return;
    const next = root.current?.querySelector('button');
    if (next) next.focus({ preventScroll: true });
    else release('focus');
  });

  const onBlur = (e: FocusEvent<HTMLDivElement>) => {
    const next = e.relatedTarget;
    if (!(next instanceof Node) || !e.currentTarget.contains(next)) {
      focusedInside.current = null;
      release('focus');
    }
  };
  return (
    <div
      ref={root}
      className={cx(styles.toast, styles[toast.tone])}
      onFocus={(e) => {
        if (e.target instanceof HTMLElement) focusedInside.current = e.target;
        if (!autoFocusing.current) hold('focus');
      }}
      onBlur={onBlur}
      onPointerEnter={() => hold('hover')}
      onPointerLeave={() => release('hover')}
    >
      <span className={styles.toastIcon} aria-hidden="true">
        <Icon name={TONE_ICON[toast.tone]} size={20} />
      </span>
      <p className={styles.toastText}>{toast.text}</p>
      {choices && (
        <ToastChoiceGroup
          choices={choices}
          pressed={rated.feel}
          // Chrome and Firefox (Android too) focus a tapped button, and a choice never dismisses the toast,
          // so nothing would blur it: a tap must not leave the focus hold behind. A key press or an
          // assistive technology on the focused choice holds, also on the choice the toast focused itself.
          onPicked={(byKey) => (byKey ? hold('focus') : release('focus'))}
        />
      )}
      {hasActions && (
        <div className={styles.toastActions}>
          {actions.map((a, i) => (
            <button
              key={a.label}
              ref={i === 0 ? firstAction : undefined}
              type="button"
              className={styles.toastAction}
              onClick={() => {
                a.onClick();
                if (a.undo) playCue('erase', sound);
                // Only this toast: the action may have raised a new one.
                dismissToast(toast.id);
              }}
            >
              {a.label}
            </button>
          ))}
        </div>
      )}
    </div>
  );
}

/** The check-off toast's feel choices (SPEC §14.4 T1): three toggles named by the question. The pressed
 *  one is the check-in's feel, read from the document, so a choice shows what is saved. A tap sets a
 *  choice, a tap on the pressed one clears it; neither dismisses the toast or restarts its timer.
 *  `onPicked(byKey)` runs only for a pick on the focused choice, and says whether it came from a key or
 *  an assistive technology (click detail 0) rather than from a pointer. Giấy on Mực, no violet (violet
 *  on Mực fails 3:1). */
function ToastChoiceGroup(props: {
  choices: ToastChoices;
  pressed: Feel | undefined;
  onPicked: (byKey: boolean) => void;
}) {
  const { choices, pressed, onPicked } = props;
  return (
    <div role="group" aria-label={vi.habit.feel.askToast} className={styles.toastChoices}>
      {FEELS.map((f) => {
        const on = pressed === f;
        return (
          <button
            key={f}
            type="button"
            className={styles.toastChoice}
            aria-pressed={on}
            onClick={(e) => {
              // Without focus on the choice, no blur would ever release a hold this pick took. A pick
              // that left focus where it was (Safari and iPad never focus a tapped button) changes no
              // hold: focus on another control of the toast still holds it, and its blur releases.
              const focused = e.currentTarget === document.activeElement;
              choices.onPick(on ? null : f);
              if (focused) onPicked(e.detail === 0);
            }}
          >
            {on && <Icon name="check" size={16} />}
            {vi.habit.feel.options[f]}
          </button>
        );
      })}
    </div>
  );
}

// ---------------------------------------------------------------------------------------------

/** Renders useUIStore().confirm (askConfirm) with Dialog, for code that has no screen of its own.
 *  Mounted once in AppShell. An action closes the dialog first, then runs (so it may open another);
 *  Esc and a scrim tap only close it. */
export function ConfirmHost() {
  const confirm = useUIStore((s) => s.confirm);
  if (!confirm) return null;
  const { id } = confirm;
  return (
    <Dialog
      key={id}
      open
      title={confirm.title}
      body={confirm.body}
      actions={confirm.actions.map((a) => ({
        label: a.label,
        variant: a.variant,
        onClick: () => {
          closeConfirm(id);
          a.onClick();
        },
      }))}
      onClose={() => closeConfirm(id)}
    />
  );
}
