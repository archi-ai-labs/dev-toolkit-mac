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
        // trimStart/trimEnd strip the same whitespace as \s, in linear time: /\s*$/ retried every
        // whitespace run inside a long statement, which is quadratic.
        const lead = p.text.slice(0, p.text.length - p.text.trimStart().length);
        const trail = p.text.slice(p.text.trimEnd().length);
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
