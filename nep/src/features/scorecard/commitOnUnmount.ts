import { useEffect, useRef } from 'react';

/** Keeps the latest value of `v` readable from cleanup functions. */
function useLatest<T>(v: T) {
  const ref = useRef(v);
  useEffect(() => {
    ref.current = v;
  });
  return ref;
}

/** Runs `commit` when the component unmounts while `dirty()` holds: a back gesture can remove a focused
 *  input before its blur reaches React. */
export function useCommitOnUnmount(dirty: () => boolean, commit: () => void) {
  const latest = useLatest({ dirty, commit });
  useEffect(
    () => () => {
      if (latest.current.dirty()) latest.current.commit();
    },
    [latest],
  );
}
