import { useEffect, useRef, useState } from 'react';
import { navState, paths, useNav } from '../../app/routes';
import { formatDateLong } from '../../copy/format';
import { contractText } from '../../copy/sentences';
import { vi } from '../../copy/vi';
import { isLive } from '../../domain/breakPlan';
import { shareText } from '../../platform/device';
import { useData, usePlan } from '../../store/selectors';
import { showToast } from '../../store/uiStore';
import { Button } from '../../ui/Button';
import { cx } from '../../ui/cx';
import { Screen, StepHeader } from '../../ui/Layout';
import { hasContract } from './guards';
import styles from './sheet.module.css';

const c = vi.breakPlan.contract;

type ShareResult = Awaited<ReturnType<typeof shareText>>;

/** Leave the card by stepping back, rather than replacing it with another route. */
const STEP_BACK = 'back';

/** B4 Thẻ cam kết (#/break/:id/contract), full screen. SPEC §13.4 B4: the habit contract as selectable
 *  text, shared only through the system share sheet (or the clipboard). The app sends nothing by itself.
 *
 *  Guard, checked once on mount: unknown plan -> '/'; ended -> /break/:id; neither partner nor
 *  consequence -> /break/:id/edit/contract (replace), unless this is the way back from that edit (its
 *  Sửa marked this history entry): then there is no card left to show and B4 steps back as well, also
 *  when the contract goes just after mount. */
export function ContractCard({ id }: { id: string }) {
  const { go, back } = useNav();
  const data = useData();
  const plan = usePlan(id);
  const entry = plan ? data.entries[plan.entryId] : undefined;
  const [manual, setManual] = useState(false);
  const sharing = useRef(false);

  const [editOpened] = useState(() => navState().editOpened === true);
  const [redirect] = useState<string | null>(() => {
    if (!plan || !entry) return paths.today;
    if (!isLive(plan)) return paths.breakPlan(id);
    if (hasContract(plan)) return null;
    return editOpened ? STEP_BACK : paths.breakEdit(id, 'contract');
  });
  // A field B2 left focused (Android's first back only closes the keyboard) saves on B2's unmount,
  // after this card first rendered: when that clears the contract, the card steps back then.
  const cleared = editOpened && !!plan && isLive(plan) && !hasContract(plan);
  const target = redirect ?? (cleared ? STEP_BACK : null);
  // StrictMode runs the effect twice on mount: a second history.back() would leave B1 as well.
  const steppedBack = useRef(false);
  useEffect(() => {
    if (target === null) return;
    if (target !== STEP_BACK) go(target, { replace: true });
    else if (!steppedBack.current) {
      steppedBack.current = true;
      back(paths.breakPlan(id));
    }
  }, [target, go, back, id]);

  if (target !== null || !plan || !entry) return null;

  const statementText = plan.statement?.text.trim();
  const statement = plan.statement && statementText ? { kind: plan.statement.kind, text: statementText } : undefined;
  const text = contractText({
    statement,
    dateLong: formatDateLong(plan.startDate),
    label: entry.label,
    tasks: [...plan.invisible, ...plan.difficult].map((t) => t.text),
    consequence: plan.unsatisfying?.consequence?.trim() || undefined,
    partner: plan.unsatisfying?.partner?.trim() || undefined,
  });
  const lines = text.split('\n');

  const share = async () => {
    if (sharing.current) return;
    sharing.current = true;
    let result: ShareResult;
    try {
      result = await shareText(c.title, text);
    } catch {
      result = 'unavailable';
    }
    sharing.current = false;
    if (result === 'copied') showToast({ text: c.copied });
    setManual(result === 'unavailable');
  };

  // Opened from B2's "Tạo thẻ cam kết": Sửa returns there, so B2 and B4 never stack on each other.
  // Otherwise this entry is marked first, so the guard knows a return from that edit when it comes.
  const edit = () => {
    if (navState().fromContractEdit === true) {
      back(paths.breakEdit(plan.id, 'contract'));
      return;
    }
    go(paths.breakContract(plan.id), { replace: true, state: { ...navState(), editOpened: true } });
    go(paths.breakEdit(plan.id, 'contract'), { state: { fromContract: true } });
  };

  return (
    <Screen
      title={c.title}
      titleSize="question"
      focusTitle
      header={<StepHeader onBack={() => back(paths.breakPlan(plan.id))} />}
      footer={
        <>
          <Button onClick={() => void share()}>{c.share}</Button>
          <div>
            <Button variant="text" onClick={edit}>
              {c.edit}
            </Button>
          </div>
        </>
      }
    >
      <div className={styles.screenBody}>
        <div className={styles.card}>
          {lines.map((line, i) => (
            <p
              key={`${i}-${line}`}
              className={cx(
                i === 0 ? styles.cardHeading : i === 1 && statement ? styles.cardStatement : styles.cardLine,
              )}
            >
              {line}
            </p>
          ))}
        </div>
        <p className={styles.meta}>{c.note}</p>
        <div role="status">{manual ? <p className={styles.line}>{c.manual}</p> : null}</div>
      </div>
    </Screen>
  );
}
