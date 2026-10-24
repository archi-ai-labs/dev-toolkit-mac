import { Fragment } from 'react';
import { identityParts } from '../copy/sentences';
import styles from './IdentityText.module.css';

/** "Tôi là người đọc sách": the fixed words in Chì, what the user wrote in Mực tím and bolder, so the
 *  person they chose stands out from the frame around it (2026-10-24). It reads as one sentence: the
 *  spaces sit outside the coloured spans, where an accessible name keeps them. */
export function IdentityText({ statements, period }: { statements: readonly string[]; period?: boolean }) {
  return (
    <>
      {identityParts(statements, period).map((p, i) => {
        const lead = /^\s*/u.exec(p.text)?.[0] ?? '';
        const trail = /\s*$/u.exec(p.text)?.[0] ?? '';
        return (
          <Fragment key={i}>
            {lead}
            <span className={p.own ? styles.own : styles.fixed}>{p.text.trim()}</span>
            {trail}
          </Fragment>
        );
      })}
    </>
  );
}
