import { useEffect, useRef } from 'react';
import { Outlet, useLocation } from 'react-router';
import { Header } from './Header';
import { Footer } from './Footer';

/**
 * App shell. On every page change (path, not query string) it scrolls to the
 * top and moves focus to <main> so keyboard and screen-reader users start at
 * the new content, not at the old focus position.
 */
export function Layout() {
  const { pathname, hash } = useLocation();
  const mainRef = useRef<HTMLElement>(null);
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
    mainRef.current?.focus({ preventScroll: true });
  }, [pathname, hash]);

  return (
    <div style={{ display: 'flex', flexDirection: 'column', minHeight: '100dvh' }}>
      <a href="#main" className="skip-link">Skip to content</a>
      <Header />
      <main id="main" ref={mainRef} tabIndex={-1} style={{ flex: 1 }}>
        <Outlet />
      </main>
      <Footer />
    </div>
  );
}
