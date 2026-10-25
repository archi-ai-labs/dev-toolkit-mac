import { useId, type ReactNode } from 'react';
import { cx } from './cx';
import { Icon, type IconName } from './Icon';
import styles from './SheetPages.module.css';

// Pages inside one sheet (the habit sheet, the plan sheet): the main page lists PageItems, each page
// opens with PageBack above its title, and may show a BigCount or a list of ActionRows.

/** The way back above a page's title: a chevron and the sheet's own title. `label` names the button
 *  ("Quay lại {title}"). */
export function PageBack({ title, label, onClick }: { title: string; label: string; onClick: () => void }) {
  return (
    <button type="button" className={styles.back} aria-label={label} onClick={onClick}>
      <Icon name="back" size={18} />
      <span className={styles.backText}>{title}</span>
    </button>
  );
}

export function PageItems({ children }: { children: ReactNode }) {
  return <ul className={styles.items}>{children}</ul>;
}

/** A link to a page: icon, name, the status line (its description), chevron. A `count` above 0 shows
 *  as a yellow number before the chevron, to draw the eye to what can still help; `countLabel` is how
 *  it is read. `glyph` replaces the icon with any 18px drawing (the entry's own activity icon). */
export function PageItem(props: {
  href: string;
  icon: IconName | { glyph: ReactNode };
  title: string;
  sub: string;
  count?: number;
  countLabel?: string;
  itemRef?: (el: HTMLAnchorElement | null) => void;
  onOpen: () => void;
}) {
  const { href, icon, title, sub, count = 0, countLabel, itemRef, onOpen } = props;
  const subId = useId();
  const countId = useId();
  return (
    <li>
      <a
        ref={itemRef}
        className={styles.item}
        href={`#${href}`}
        aria-label={title}
        aria-describedby={count > 0 ? `${subId} ${countId}` : subId}
        onClick={(e) => {
          e.preventDefault();
          onOpen();
        }}
      >
        <span className={styles.itemIcon}>{typeof icon === 'string' ? <Icon name={icon} size={18} /> : icon.glyph}</span>
        <span className={styles.itemText}>
          <span className={styles.itemTitle}>{title}</span>
          <span id={subId} className={styles.itemSub}>
            {sub}
          </span>
        </span>
        {count > 0 ? (
          <span className={styles.badge}>
            <span aria-hidden="true">{count}</span>
            <span id={countId} className="visually-hidden">
              {countLabel ?? count}
            </span>
          </span>
        ) : null}
        <Icon name="chevron" size={18} />
      </a>
    </li>
  );
}

/** "18" over "lần". `built` paints a count of the user's own repetitions in Mực tím once above 0. */
export function BigCount({ value, unit, built }: { value: number; unit: string; built?: boolean }) {
  return (
    <p className={styles.count}>
      <span className={cx(styles.number, built && value > 0 && styles.built)}>{value}</span>{' '}
      <span className={styles.unit}>{unit}</span>
    </p>
  );
}

/** A group of ActionRows; `apart` sets a risky action off from the rest. */
export function ActionRows({ apart, children }: { apart?: boolean; children: ReactNode }) {
  return <ul className={cx(styles.rows, apart && styles.rowsApart)}>{children}</ul>;
}

/** One full-width button named by its action, with its line in Chì as the description, and a chevron.
 *  `children` render under the button. */
export function ActionRow(props: { title: string; sub?: string; onClick: () => void; tone?: 'danger'; children?: ReactNode }) {
  const { title, sub, onClick, tone, children } = props;
  const subId = useId();
  return (
    <li className={styles.rowItem}>
      <button
        type="button"
        className={cx(styles.row, tone === 'danger' && styles.danger)}
        aria-label={title}
        aria-describedby={sub ? subId : undefined}
        onClick={onClick}
      >
        <span className={styles.rowText}>
          <span className={styles.rowTitle}>{title}</span>
          {sub ? (
            <span id={subId} className={styles.rowSub}>
              {sub}
            </span>
          ) : null}
        </span>
        <Icon name="chevron" size={18} />
      </button>
      {children}
    </li>
  );
}
