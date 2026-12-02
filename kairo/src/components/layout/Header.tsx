import { useEffect, useRef, useState } from 'react';
import { Link, NavLink, useLocation } from 'react-router';
import { Menu, X } from 'lucide-react';
import { Logo } from '@/components/brand/Logo';
import { initials } from '@/components/course/InstructorChip';
import { ButtonLink } from '@/components/ui/Button';
import { useActiveStudent } from '@/hooks/useStudent';
import { primaryNav, studentNav } from './navigation';
import styles from './Header.module.css';

export function Header() {
  const student = useActiveStudent();
  const nav = student ? studentNav : primaryNav;
  const [menuOpen, setMenuOpen] = useState(false);
  const [scrolled, setScrolled] = useState(false);
  const location = useLocation();
  const toggleRef = useRef<HTMLButtonElement>(null);
  const panelRef = useRef<HTMLDivElement>(null);

  // Close the mobile menu whenever the route changes.
  useEffect(() => setMenuOpen(false), [location.pathname, location.search]);

  useEffect(() => {
    const onScroll = () => setScrolled(window.scrollY > 4);
    onScroll();
    window.addEventListener('scroll', onScroll, { passive: true });
    return () => window.removeEventListener('scroll', onScroll);
  }, []);

  // Mobile menu: lock scroll, focus first link, close on Escape, close if resized to desktop.
  useEffect(() => {
    if (!menuOpen) return;
    document.body.classList.add('is-locked');
    panelRef.current?.querySelector<HTMLElement>('a')?.focus();

    const onKey = (event: KeyboardEvent) => {
      if (event.key === 'Escape') {
        setMenuOpen(false);
        toggleRef.current?.focus();
      }
    };
    const desktop = window.matchMedia('(min-width: 961px)');
    const onChange = () => desktop.matches && setMenuOpen(false);
    document.addEventListener('keydown', onKey);
    desktop.addEventListener('change', onChange);
    return () => {
      document.body.classList.remove('is-locked');
      document.removeEventListener('keydown', onKey);
      desktop.removeEventListener('change', onChange);
    };
  }, [menuOpen]);

  return (
    <header className={`${styles.header} ${scrolled || menuOpen ? styles.raised : ''}`}>
      <div className={`container ${styles.bar}`}>
        <Link to="/" className={styles.brand} aria-label="KAIRO home">
          <Logo size="sm" />
        </Link>

        <nav className={styles.desktopNav} aria-label="Main">
          <ul>
            {nav.map((item) => (
              <li key={item.to}>
                <NavLink to={item.to} end={item.end} className={({ isActive }) => `${styles.link} ${isActive ? styles.active : ''}`}>
                  {item.label}
                </NavLink>
              </li>
            ))}
          </ul>
        </nav>

        <div className={styles.actions}>
          {student ? (
            <NavLink to="/profile" className={({ isActive }) => `${styles.profile} ${isActive ? styles.profileActive : ''}`} aria-label="Profile">
              <span className={styles.avatar} aria-hidden="true">{initials(student.profile.name)}</span>
              <span className={styles.profileLabel}>Profile</span>
            </NavLink>
          ) : (
            <>
              <ButtonLink to="/demo" variant="ghost" size="sm" className={styles.signIn}>
                Student Demo
              </ButtonLink>
              <ButtonLink to="/sign-in" variant="ghost" size="sm" className={styles.signIn}>
                Sign In
              </ButtonLink>
              <ButtonLink to="/get-started" size="sm" className={styles.getStarted}>
                Get Started
              </ButtonLink>
            </>
          )}
          <button
            ref={toggleRef}
            type="button"
            className={styles.menuToggle}
            aria-expanded={menuOpen}
            aria-controls="mobile-menu"
            aria-label={menuOpen ? 'Close menu' : 'Open menu'}
            onClick={() => setMenuOpen((open) => !open)}
          >
            {menuOpen ? <X aria-hidden="true" /> : <Menu aria-hidden="true" />}
          </button>
        </div>
      </div>

      <div
        id="mobile-menu"
        ref={panelRef}
        className={`${styles.mobilePanel} ${menuOpen ? styles.open : ''}`}
        hidden={!menuOpen}
      >
        <nav aria-label="Main (mobile)">
          <ul className={styles.mobileList}>
            {nav.map((item) => (
              <li key={item.to}>
                <NavLink to={item.to} end={item.end} className={({ isActive }) => `${styles.mobileLink} ${isActive ? styles.mobileActive : ''}`}>
                  {item.label}
                </NavLink>
              </li>
            ))}
          </ul>
        </nav>
        <div className={styles.mobileActions}>
          {student ? (
            <ButtonLink to="/profile" variant="secondary" size="lg" block>
              Profile
            </ButtonLink>
          ) : (
            <>
              <ButtonLink to="/get-started" size="lg" block>
                Get Started
              </ButtonLink>
              <ButtonLink to="/demo" variant="secondary" size="lg" block>
                Student Demo
              </ButtonLink>
              <ButtonLink to="/sign-in" variant="ghost" size="lg" block>
                Sign In
              </ButtonLink>
            </>
          )}
          <p className={styles.mobileTagline}>learn(); build(); repeat();</p>
        </div>
      </div>
    </header>
  );
}
