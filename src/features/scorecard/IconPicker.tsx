import { useId } from 'react';
import { vi } from '../../copy/vi';
import type { PlainMark } from '../../copy/vi/icons';
import type { ActivityIcon, EntryIcon } from '../../domain/activityIcon';
import { ActivityGlyph } from '../../ui/activityIcons';
import { ICON_SECTIONS } from '../../ui/iconSections';
import styles from './IconPicker.module.css';

const t = vi.icons;

/** The plain mark the timeline draws when a row has no icon: an entry's round node, a habit's square. */
function PlainGlyph({ plain }: { plain: PlainMark }) {
  return <span className={styles[plain]} aria-hidden="true" />;
}

/** A row's icon as the "Biểu tượng" item of its sheet shows it: the one on the timeline. */
export function IconGlyph({ icon, plain, size = 18 }: { icon: EntryIcon; plain: PlainMark; size?: number }) {
  return icon === 'dot' ? <PlainGlyph plain={plain} /> : <ActivityGlyph name={icon} size={size} />;
}

/** Biểu tượng page of the entry sheet (T1a) and the habit sheet (T1b). One radio group: "Tự chọn theo
 *  tên" (nothing stored, so the icon follows the name; `auto` is what the name gives now), the row's
 *  plain mark ("Chỉ chấm tròn" for an entry, "Chỉ ô vuông" for a habit), then every icon by group, each
 *  read by its name. A pick saves at once and the page stays open. */
export function IconPicker(props: {
  legend: string;
  icon: EntryIcon | undefined;
  auto: ActivityIcon | undefined;
  plain: PlainMark;
  onPick: (icon: EntryIcon | undefined) => void;
}) {
  const { legend, icon: picked, auto, plain, onPick } = props;
  const name = useId();

  return (
    <fieldset className={styles.picker}>
      <legend className="visually-hidden">{legend}</legend>

      <div className={styles.options}>
        <label className={styles.option}>
          <input type="radio" className="visually-hidden" name={name} checked={picked === undefined} onChange={() => onPick(undefined)} />
          <span className={styles.radio} aria-hidden="true" />
          <span className={styles.optionIcon}>{auto ? <ActivityGlyph name={auto} size={20} /> : <PlainGlyph plain={plain} />}</span>
          <span className={styles.optionText}>
            <span className={styles.optionTitle}>{t.auto}</span>
            <span className={styles.optionSub}>{auto ? t.autoNow(t.names[auto]) : t.autoNone(plain)}</span>
          </span>
        </label>
        <label className={styles.option}>
          <input type="radio" className="visually-hidden" name={name} checked={picked === 'dot'} onChange={() => onPick('dot')} />
          <span className={styles.radio} aria-hidden="true" />
          <span className={styles.optionIcon}>
            <PlainGlyph plain={plain} />
          </span>
          <span className={styles.optionText}>
            <span className={styles.optionTitle}>{t.plain(plain)}</span>
          </span>
        </label>
      </div>

      {ICON_SECTIONS.map((section) => (
        <div key={section.id} role="group" aria-labelledby={`${name}-${section.id}`} className={styles.section}>
          <h3 id={`${name}-${section.id}`} className={styles.heading}>
            {t.sections[section.id]}
          </h3>
          <div className={styles.tiles}>
            {section.icons.map((icon) => (
              <label key={icon} className={styles.tile}>
                <input
                  type="radio"
                  className="visually-hidden"
                  name={name}
                  aria-label={t.names[icon]}
                  checked={picked === icon}
                  onChange={() => onPick(icon)}
                />
                <ActivityGlyph name={icon} size={22} />
              </label>
            ))}
          </div>
        </div>
      ))}
    </fieldset>
  );
}
