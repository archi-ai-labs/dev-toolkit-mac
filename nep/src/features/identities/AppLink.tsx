import type { AnchorHTMLAttributes, MouseEvent, Ref } from 'react';
import { useNav } from '../../app/routes';

export interface AppLinkProps extends Omit<AnchorHTMLAttributes<HTMLAnchorElement>, 'href'> {
  /** In-app path, e.g. paths.habit(id). */
  to: string;
  ref?: Ref<HTMLAnchorElement>;
}

/** A real link (it can be opened in a new tab) that navigates in-app on a plain click, so the
 *  history depth that sheets and back buttons rely on is kept. Same contract as the tab bar. */
export function AppLink({ to, onClick, ref, children, ...rest }: AppLinkProps) {
  const { go } = useNav();
  const handleClick = (e: MouseEvent<HTMLAnchorElement>) => {
    onClick?.(e);
    if (e.defaultPrevented || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey || e.button !== 0) return;
    e.preventDefault();
    go(to);
  };
  return (
    <a {...rest} ref={ref} href={`#${to}`} onClick={handleClick}>
      {children}
    </a>
  );
}
