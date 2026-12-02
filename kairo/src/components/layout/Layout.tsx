import { Outlet } from 'react-router';
import { DemoBar } from '@/components/student/DemoBar';
import { useRouteFocus } from '@/hooks/useRouteFocus';
import { Header } from './Header';
import { Footer } from './Footer';

/** App shell for every page except the learning environment (see LearnLayout). */
export function Layout() {
  const mainRef = useRouteFocus<HTMLElement>();

  return (
    <div style={{ display: 'flex', flexDirection: 'column', minHeight: '100dvh' }}>
      <a href="#main" className="skip-link">Skip to content</a>
      <DemoBar />
      <Header />
      <main id="main" ref={mainRef} tabIndex={-1} style={{ flex: 1 }}>
        <Outlet />
      </main>
      <Footer />
    </div>
  );
}
