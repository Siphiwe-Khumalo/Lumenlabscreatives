import { Link, Outlet } from 'react-router';
import { LayoutDashboard } from 'lucide-react';
import { Logo } from '@/components/brand/Logo';
import { DemoBar } from '@/components/student/DemoBar';
import { ButtonLink } from '@/components/ui/Button';
import { useRouteFocus } from '@/hooks/useRouteFocus';
import styles from './LearnLayout.module.css';

/** Focused shell for the learning environment: no site navigation or footer to distract from the lesson. */
export function LearnLayout() {
  const mainRef = useRouteFocus<HTMLElement>();

  return (
    <div className={styles.shell}>
      <a href="#main" className="skip-link">Skip to lesson</a>
      <DemoBar />
      <header className={styles.header}>
        <Link to="/" className={styles.brand} aria-label="KAIRO home"><Logo size="sm" /></Link>
        <ButtonLink to="/dashboard" variant="ghost" size="sm" iconStart={<LayoutDashboard aria-hidden="true" />}>Dashboard</ButtonLink>
      </header>
      <main id="main" ref={mainRef} tabIndex={-1} className={styles.main}>
        <Outlet />
      </main>
    </div>
  );
}
