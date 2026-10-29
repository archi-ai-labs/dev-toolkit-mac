import { useEffect, useId, useMemo, useRef, useState } from 'react';
import { useRoute } from 'wouter';
import { depthNow, ENTRY_PAGES, isEntryPage, navState, paths, useNav, type EntryPage } from '../../app/routes';
import { formatMin, scheduleLabel } from '../../copy/format';
import { capitalizeFirst, lowerFirst } from '../../copy/sentences';
import { vi } from '../../copy/vi';
import { autoIcon, shownIcon } from '../../domain/activityIcon';
import { avoidedTotal, canStartPlan, isLive as isLivePlan, latestPlanFor } from '../../domain/breakPlan';
import {
  archiveEntry,
  moveEntry,
  placeEntryByTime,
  rateEntry,
  updateEntry,
  type EntryPatch,
} from '../../domain/commands';
import { isDomainError } from '../../domain/errors';
import { own } from '../../domain/records';
import { beforeWake, outOfOrder } from '../../domain/scorecard';
import type { AnchorRef, AppData, Id, Minute, Rating, ScorecardEntry } from '../../domain/types';
import { apply, revertUndo, useAppStore } from '../../store/appStore';
import { useData, useLivePlan, useProgress, useSettings, useSortedEntries } from '../../store/selectors';
import { showToast } from '../../store/uiStore';
import { Button } from '../../ui/Button';
import { ScheduleField, Switch } from '../../ui/Field';
import { Icon, type IconName } from '../../ui/Icon';
import { Sheet } from '../../ui/Overlay';
import { ActionRow, ActionRows, PageBack, PageItem, PageItems } from '../../ui/SheetPages';
import { useStartBreak } from '../break/start';
import { useStartHabit } from '../wizard/start';
import { TextCommitField, TimeCommitField } from './CommitFields';
import styles from './EntrySheet.module.css';
import { IconGlyph, IconPicker, IconTitleTile } from './IconPicker';
import { ReanchorDialog } from './ReanchorDialog';

const t = vi.today.entry;
const RATINGS: readonly Rating[] = ['+', '=', '-'];
const RATING_ICONS: Record<Rating, IconName> = { '+': 'thumbUp', '=': 'minus', '-': 'thumbDown' };
const PAGE_ICONS: Record<Exclude<EntryPage, 'bieu-tuong'>, IconName> = { gio: 'clock', ten: 'pencil', 'thu-tu': 'sort' };


/** "06:50, hằng ngày" under the title; with `withPlace`, "06:50, ở bếp, hằng ngày" for Giờ, nơi, lịch. */
function whenLine(entry: ScorecardEntry, withPlace: boolean): string {
  const schedule = scheduleLabel(entry.schedule);
  // A day list ("T2, T4") keeps its capitals mid-sentence; "Hằng ngày" does not.
  const inline = entry.schedule.kind === 'custom' ? schedule : lowerFirst(schedule);
  const time = entry.timeMin === undefined ? undefined : formatMin(entry.timeMin);
  return capitalizeFirst(t.when(inline, time, withPlace ? entry.location?.trim() || undefined : undefined));
}

/** Runs a store command; a DomainError leaves the document as it was. */
function run<T>(fn: () => T): T | undefined {
  try {
    return fn();
  } catch (e) {
    if (isDomainError(e)) return undefined;
    throw e;
  }
}

/** The time prompt under "Khoảng mấy giờ" (SPEC §4 O2 "Out-of-order time"), one at most: the wake
 *  bookend is later (nothing goes above it, so offer its time; checked first, as no move fixes it), or a
 *  timed entry above it is later (move it by time). */
type TimePrompt = { kind: 'order'; aboveId: Id } | { kind: 'wake'; wakeId: Id };

function timePrompt(data: AppData, id: Id, dayStartMin: Minute): TimePrompt | null {
  const wake = beforeWake(data.entries, id, dayStartMin);
  if (wake) return { kind: 'wake', wakeId: wake.wakeId };
  const ooo = outOfOrder(data.entries, id, dayStartMin);
  return ooo ? { kind: 'order', aboveId: ooo.above } : null;
}

/** The entry is still on the day (not deleted while its sheet closes). */
const isLive = (id: Id) => {
  const e = own(useAppStore.getState().data.entries, id);
  return e !== undefined && e.archivedAt === undefined;
};

/** Where the entry sits among its neighbours, as far as there are any. */
function orderLine(prev: string | undefined, next: string | undefined): string | null {
  if (prev && next) return t.orderBetween(prev, next);
  if (prev) return t.orderAfter(prev);
  return next ? t.orderBefore(next) : null;
}

/** T1a Entry sheet content (#/entry/:id), incl. the delete-with-dependents re-anchor dialog. SPEC §4 T1a,
 *  with the break-plan top block of §13.4 T1a. The main page holds what is decided about the entry: what
 *  to do next with it and its rating. Three items open pages of the same sheet for its fields
 *  (#/entry/:id/{gio|ten|thu-tu}); a page goes back to the main page with its own button, Esc or the
 *  system back, and focus returns to the item that opened it.
 *
 *  History state it reads and writes: the plan links push B1 with `{ fromEntry: id }`, or go back to
 *  it when B1 pushed this sheet (`{ fromPlan: planId }`, written by B1). */
export function EntrySheet(props: { id: string; onClose: () => void }) {
  const { id, onClose } = props;
  const { go, back, unwind } = useNav();
  const entry = useAppStore((s) => own(s.data.entries, id));
  const progress = useProgress();
  const { dayStartMin } = useSettings();
  const sorted = useSortedEntries();
  const data = useData();
  const livePlan = useLivePlan(id);
  const startHabit = useStartHabit();
  const startBreak = useStartBreak();
  const ratingName = useId();
  const startHintId = useId();
  const [prompt, setPrompt] = useState<TimePrompt | null>(null);
  const [reanchorOpen, setReanchorOpen] = useState(false);
  const timeRef = useRef<HTMLDivElement>(null);
  const [, params] = useRoute<{ id: string; page: string }>('/entry/:id/:page');
  const page = params?.id === id && isEntryPage(params.page) ? params.page : undefined;

  // Back on the main page, focus returns to the item whose page just closed. The Sheet has put it on
  // the title first.
  const items = useRef<Partial<Record<EntryPage, HTMLAnchorElement | null>>>({});
  const shownPage = useRef(page);
  useEffect(() => {
    const from = shownPage.current;
    shownPage.current = page;
    if (page === undefined && from !== undefined) items.current[from]?.focus();
  }, [page]);

  // Unknown or already deleted id -> '/'. Checked once: deleting from this sheet archives the entry
  // while the sheet is closing, and that must not trigger a second navigation.
  const [unknownAtOpen] = useState(() => entry === undefined || entry.archivedAt !== undefined);
  useEffect(() => {
    if (unknownAtOpen) go(paths.today, { replace: true });
  }, [go, unknownAtOpen]);

  // The entry's latest plan, when it has ended: the text button "Kế hoạch trước: …" (SPEC §13.4 T1a).
  const previousPlan = useMemo(() => {
    if (!entry || entry.archivedAt) return undefined;
    const latest = latestPlanFor(data, id);
    return latest && !isLivePlan(latest) ? latest : undefined;
  }, [data, entry, id]);
  const canStart = useMemo(() => entry !== undefined && canStartPlan(data, id).ok, [data, entry, id]);

  if (!entry || unknownAtOpen) return null;

  const isBookend = entry.role !== undefined;
  const index = sorted.findIndex((e) => e.id === id);
  const prev = sorted[index - 1];
  const next = sorted[index + 1];
  const canUp = !isBookend && index > 0 && prev !== undefined && prev.role !== 'wake';
  const canDown = !isBookend && index >= 0 && next !== undefined && next.role !== 'sleep';
  const promptEntry = prompt
    ? sorted.find((e) => e.id === (prompt.kind === 'order' ? prompt.aboveId : prompt.wakeId))
    : undefined;

  const toMain = () => back(paths.entry(id));

  const save = (patch: EntryPatch) => {
    if (!isLive(id)) return undefined;
    return run(() => apply(updateEntry, { id, patch }));
  };

  const saveTime = (timeMin: Minute | undefined) => {
    const saved = save({ timeMin });
    setPrompt(saved && timeMin !== undefined ? timePrompt(saved, id, dayStartMin) : null);
  };

  // The prompt's buttons go away with it: focus returns to the time field the prompt was about.
  const answerPrompt = (then: TimePrompt | null) => {
    setPrompt(then);
    timeRef.current?.querySelector<HTMLElement>('input')?.focus();
  };

  const placeByTime = () => {
    run(() => apply(placeEntryByTime, { id }));
    answerPrompt(null);
  };

  // The earlier wake time alone can leave the entry below later ones: it is placed by time too.
  const moveWake = (wakeId: Id) => {
    if (entry.timeMin !== undefined) run(() => apply(updateEntry, { id: wakeId, patch: { timeMin: entry.timeMin } }));
    run(() => apply(placeEntryByTime, { id }));
    answerPrompt(null);
  };

  const move = (dir: 'up' | 'down') => {
    if (dir === 'up' ? !canUp : !canDown) return;
    run(() => apply(moveEntry, { id, dir }));
  };

  // B1 and this sheet link to each other: when that plan's B1 is right underneath, go back to it
  // instead of stacking another copy (as B2 and B4 do).
  const openPlan = (planId: Id) => {
    if (navState().fromPlan === planId) back();
    else go(paths.breakPlan(planId), { state: { fromEntry: id } });
  };

  // Opened from B1 ("Sửa việc này"), closing would land on the plan sheet of an entry that is gone:
  // close it and any page of it, back to where B1 was opened from. `planBase` is the depth of B1's
  // main page. A B1 at the bottom of history has nothing under it: this lands on it, and its own
  // guard replaces it with Ngày.
  const leaveDeleted = () => {
    const { fromPlan, planBase } = navState();
    const overPlan = typeof fromPlan === 'string' && own(useAppStore.getState().data.breakPlans, fromPlan)?.entryId === id;
    if (!overPlan) {
      onClose();
      return;
    }
    const base = typeof planBase === 'number' ? planBase : depthNow() - 1;
    unwind(Math.max(base - 1, 0), () => {});
  };

  const remove = (reanchorTo?: AnchorRef) => {
    // archiveEntry ends a live plan in the same command, so one "Hoàn tác" restores both (SPEC §13.2).
    const text = livePlan ? vi.breakPlan.deleted(entry.label) : vi.today.entry.removed(entry.label);
    try {
      apply(archiveEntry, reanchorTo ? { id, reanchorTo } : { id }, { undoLabel: text });
    } catch (e) {
      if (isDomainError(e, 'ANCHOR_HAS_DEPENDENTS')) {
        setReanchorOpen(true);
        return;
      }
      if (isDomainError(e)) return;
      throw e;
    }
    setReanchorOpen(false);
    leaveDeleted();
    showToast({
      text,
      // The toast closes itself after the action.
      actions: [{ label: vi.common.undo, onClick: () => revertUndo(), undo: true }],
    });
  };

  const timeField = (
    <div className={styles.prompt} ref={timeRef}>
      <TimeCommitField label={t.timeField} value={entry.timeMin} onCommit={saveTime} />
      <div role="status">
        {prompt && promptEntry?.timeMin !== undefined && entry.timeMin !== undefined ? (
          <div className={styles.prompt}>
            <p className={styles.promptText}>
              {prompt.kind === 'order'
                ? t.outOfOrder(formatMin(entry.timeMin), formatMin(promptEntry.timeMin))
                : t.beforeWake(formatMin(entry.timeMin), promptEntry.label, formatMin(promptEntry.timeMin))}
            </p>
            <div className={styles.promptActions}>
              {prompt.kind === 'order' ? (
                <Button variant="text" onClick={placeByTime}>
                  {t.outOfOrderMove}
                </Button>
              ) : (
                <Button variant="text" onClick={() => moveWake(prompt.wakeId)}>
                  {t.beforeWakeMove}
                </Button>
              )}
              <Button variant="text" onClick={() => answerPrompt(null)}>
                {t.outOfOrderKeep}
              </Button>
            </div>
          </div>
        ) : null}
      </div>
    </div>
  );

  // Bookends keep their place (the wake entry first, sleep last), so they have no Thứ tự page. Biểu tượng
  // opens from the icon beside the title, not from an item.
  const pages = ENTRY_PAGES.filter(
    (p): p is Exclude<EntryPage, 'bieu-tuong'> => p !== 'bieu-tuong' && (p !== 'thu-tu' || !isBookend),
  );
  const itemSub: Record<Exclude<EntryPage, 'bieu-tuong'>, string> = {
    gio: whenLine(entry, true),
    ten: entry.label,
    'thu-tu': t.orderSub,
  };

  return (
    <Sheet
      open
      onClose={page ? toMain : onClose}
      title={page ? t.pages[page] : entry.label}
      page={page ?? 'main'}
      titleSub={page ? undefined : whenLine(entry, false)}
      titleAside={
        page ? undefined : entry.role ? (
          // The sun or the moon stays, so there is nothing to change.
          <IconTitleTile glyph={<Icon name={entry.role === 'wake' ? 'sunrise' : 'moon'} size={22} />} plain="dot" />
        ) : (
          <IconTitleTile
            glyph={<IconGlyph icon={shownIcon(entry)} plain="dot" size={22} />}
            plain="dot"
            line={vi.icons.line(entry.icon, autoIcon(entry.label), 'dot')}
            href={paths.entryPage(id, 'bieu-tuong')}
            linkRef={(el) => {
              items.current['bieu-tuong'] = el;
            }}
            onOpen={() => go(paths.entryPage(id, 'bieu-tuong'))}
          />
        )
      }
      lead={page ? <PageBack title={entry.label} label={t.backTo(entry.label)} onClick={toMain} /> : undefined}
    >
      {page === 'bieu-tuong' ? (
        // A bookend reached by a link: it keeps the sun or the moon, and says so.
        entry.role ? (
          <p className={styles.orderAt}>{t.iconFixed[entry.role]}</p>
        ) : (
          <IconPicker
            legend={t.pages['bieu-tuong']}
            icon={entry.icon}
            auto={autoIcon(entry.label)}
            plain="dot"
            onPick={(icon) => save({ icon })}
          />
        )
      ) : page === 'gio' ? (
        <div className={styles.fields}>
          {timeField}

          <TextCommitField
            label={t.durationField}
            unit={t.durationUnit}
            inputMode="numeric"
            value={entry.durationMin === undefined ? '' : String(entry.durationMin)}
            onCommit={(raw) => {
              const v = raw.trim();
              if (!v) {
                if (entry.durationMin !== undefined) save({ durationMin: undefined });
                return '';
              }
              const n = Number(v);
              if (!Number.isInteger(n) || n <= 0 || n >= 1440) return null;
              if (n !== entry.durationMin) save({ durationMin: n });
              return String(n);
            }}
          />

          <TextCommitField
            label={t.locationField}
            value={entry.location ?? ''}
            onCommit={(raw) => {
              const location = raw.trim().replace(/\s+/g, ' ');
              if (location !== (entry.location ?? '')) save({ location: location || undefined });
              return location;
            }}
          />

          <ScheduleField label={t.scheduleField} value={entry.schedule} onChange={(schedule) => save({ schedule })} />

          <Switch
            label={t.rushedSwitch}
            checked={entry.oftenRushed === true}
            onChange={(v) => save({ oftenRushed: v || undefined })}
          />
        </div>
      ) : page === 'ten' ? (
        <div className={styles.fields}>
          <TextCommitField
            label={t.labelField}
            value={entry.label}
            onCommit={(raw) => {
              const label = raw.trim().replace(/\s+/g, ' ');
              if (!label) return null; // an entry always has a name; revert
              if (label !== entry.label) save({ label });
              return label;
            }}
          />

          <Switch
            label={t.eventSwitch}
            hint={t.eventHint}
            checked={entry.kind === 'event'}
            onChange={(v) => save({ kind: v ? 'event' : 'action' })}
          />

          <TextCommitField
            label={t.ratingNote}
            value={entry.ratingNote ?? ''}
            onCommit={(raw) => {
              const note = raw.trim();
              if (note !== (entry.ratingNote ?? '')) save({ ratingNote: note || undefined });
              return note;
            }}
          />
        </div>
      ) : page === 'thu-tu' ? (
        <div className={styles.fields}>
          {/* Says where the entry is now, and again after each move. */}
          <p role="status" className={styles.orderAt}>
            {entry.role ? t.orderFixed[entry.role] : orderLine(prev?.label, next?.label)}
          </p>
          {/* Disabled, not hidden, for bookends reached by a link. Plain buttons, because ui/Button owns
              aria-disabled for its "missing" message. */}
          <div role="group" aria-label={t.orderGroup} className={styles.orderButtons}>
            <button type="button" className={styles.order} aria-disabled={canUp ? undefined : true} onClick={() => move('up')}>
              {t.up}
            </button>
            <button
              type="button"
              className={styles.order}
              aria-disabled={canDown ? undefined : true}
              onClick={() => move('down')}
            >
              {t.down}
            </button>
          </div>
        </div>
      ) : (
        <div className={styles.content}>
          {livePlan ? (
            // Not an anchor while it has a plan, so no "+ Thêm thói quen sau việc này".
            <div className={styles.plan}>
              <p className={styles.planText}>{vi.breakPlan.live(avoidedTotal(livePlan))}</p>
              <div>
                <Button variant="secondary" onClick={() => openPlan(livePlan.id)}>
                  {vi.breakPlan.open}
                </Button>
              </div>
            </div>
          ) : canStart ? (
            // A '−' entry: a secondary start, never the primary, and the bad act is not offered as the
            // first cue for a new habit (the anchor picker still lists it).
            <div className={styles.plan}>
              <div>
                <Button variant="secondary" aria-describedby={startHintId} onClick={() => startBreak(id)}>
                  {vi.breakPlan.start}
                </Button>
              </div>
              <p id={startHintId} className={styles.note}>
                {vi.breakPlan.startHint}
              </p>
            </div>
          ) : entry.role === 'sleep' ? null : progress.ratedAt ? (
            <Button variant="secondary" onClick={() => startHabit({ anchor: { type: 'entry', id } })}>
              {t.addHabit}
            </Button>
          ) : (
            <div>
              <Button variant="text" onClick={() => go(paths.editDayRate)}>
                {t.rateFirst}
              </Button>
            </div>
          )}

          {!livePlan && previousPlan ? (
            <div>
              <Button variant="text" onClick={() => openPlan(previousPlan.id)}>
                {vi.breakPlan.previous(avoidedTotal(previousPlan))}
              </Button>
            </div>
          ) : null}

          <fieldset className={styles.rating}>
            <legend className={styles.legend}>{t.ratingAsk}</legend>
            <div className={styles.tiles}>
              {RATINGS.map((r) => (
                <label key={r} className={styles.tile}>
                  <input
                    type="radio"
                    className="visually-hidden"
                    name={ratingName}
                    checked={entry.rating === r}
                    onChange={() => {
                      if (isLive(id)) run(() => apply(rateEntry, { id, rating: r, note: entry.ratingNote }));
                    }}
                  />
                  <Icon name={RATING_ICONS[r]} size={22} />
                  <span>{t.ratingShort[r]}</span>
                </label>
              ))}
            </div>
          </fieldset>

          <div className={styles.why}>
            <Button variant="text" onClick={() => go(paths.aboutCard('nhin'))}>
              {t.whyLink}
            </Button>
          </div>

          <PageItems>
            {pages.map((p) => (
              <PageItem
                key={p}
                href={paths.entryPage(id, p)}
                icon={PAGE_ICONS[p]}
                title={t.pages[p]}
                sub={itemSub[p]}
                itemRef={(el) => {
                  items.current[p] = el;
                }}
                onOpen={() => go(paths.entryPage(id, p))}
              />
            ))}
          </PageItems>

          {isBookend ? null : (
            <ActionRows apart>
              <ActionRow title={t.remove} sub={t.removeSub} tone="danger" onClick={() => remove()} />
            </ActionRows>
          )}
        </div>
      )}

      <ReanchorDialog
        entry={entry}
        open={reanchorOpen}
        onCancel={() => setReanchorOpen(false)}
        onConfirm={(to) => remove(to)}
      />
    </Sheet>
  );
}
