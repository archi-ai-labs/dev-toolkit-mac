import { render } from '@testing-library/react';
import { Fragment, type ReactNode } from 'react';
import { describe, expect, it } from 'vitest';
import { identityParts } from '../copy/sentences';
import { IdentityText } from './IdentityText';
import styles from './IdentityText.module.css';

/** The component as it was before trimStart/trimEnd, kept only as the reference: same markup, but
 *  /\s*$/ retried every whitespace run inside a long statement, which is quadratic. */
function OldIdentityText({ statements, period }: { statements: readonly string[]; period?: boolean }) {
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

const markup = (node: ReactNode) => render(<p>{node}</p>).container.innerHTML;

describe('IdentityText', () => {
  it('reads as one sentence, the spaces outside the spans', () => {
    const { container } = render(
      <p>
        <IdentityText statements={['đọc sách', 'giữ sức khỏe.']} />
      </p>,
    );
    expect(container.textContent).toBe('Tôi là người đọc sách và người giữ sức khỏe.');
    expect([...container.querySelectorAll('span')].map((s) => s.textContent)).toEqual([
      'Tôi là người',
      'đọc sách',
      'và người',
      'giữ sức khỏe',
      '.',
    ]);
  });

  it('renders the same markup as before', () => {
    const lists: string[][] = [
      [],
      ['đọc sách'],
      ['đọc sách', 'giữ sức khỏe', 'viết code cẩn thận'],
      ['  đọc   sách  '],
      [' đọc sách ', 'a\tb'],
    ];
    for (const statements of lists) {
      for (const period of [true, false]) {
        expect(markup(<IdentityText statements={statements} period={period} />)).toBe(
          markup(<OldIdentityText statements={statements} period={period} />),
        );
      }
    }
  });

  it('stays linear on a long run of spaces inside a statement', () => {
    const long = `a${' '.repeat(200_000)}b`;
    const started = performance.now();
    render(<IdentityText statements={[long]} />);
    expect(performance.now() - started).toBeLessThan(500);
  });
});
