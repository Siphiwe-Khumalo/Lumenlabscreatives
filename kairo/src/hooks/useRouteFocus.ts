import { useEffect, useRef } from 'react';
import { useLocation } from 'react-router';

/**
 * On every page change (path, not query string) scrolls to the top and moves
 * focus to the main element, so keyboard and screen-reader users start at the
 * new content, not at the old focus position.
 */
export function useRouteFocus<T extends HTMLElement>() {
  const { pathname, hash } = useLocation();
  const ref = useRef<T>(null);
  // Compare with the previous location rather than a "first render" flag,
  // so the effect is safe when React runs it twice in development.
  const previous = useRef({ pathname, hash });

  useEffect(() => {
    if (previous.current.pathname === pathname && previous.current.hash === hash) return;
    previous.current = { pathname, hash };
    if (hash) {
      document.getElementById(hash.slice(1))?.scrollIntoView();
      return;
    }
    window.scrollTo(0, 0);
    ref.current?.focus({ preventScroll: true });
  }, [pathname, hash]);

  return ref;
}
