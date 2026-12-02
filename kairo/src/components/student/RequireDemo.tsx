import { Outlet, useLocation } from 'react-router';
import { FlaskConical } from 'lucide-react';
import { ButtonLink } from '@/components/ui/Button';
import { EmptyState } from '@/components/ui/EmptyState';
import { useActiveStudent } from '@/hooks/useStudent';
import { useDocumentTitle } from '@/hooks/useDocumentTitle';

/**
 * Route wrapper for student pages. This is not access control: it only makes
 * sure a demo student exists. Real accounts and protection arrive in Phase 3.
 */
export function RequireDemo() {
  const student = useActiveStudent();
  return student ? <Outlet context={student} /> : <DemoNeeded />;
}

function DemoNeeded() {
  useDocumentTitle('Student demo');
  const { pathname } = useLocation();
  return (
    <div className="container" style={{ paddingBlock: 'var(--sp-section)' }}>
      <EmptyState
        headingLevel="h1"
        icon={<FlaskConical />}
        title="This page is part of the student demo"
        description={<p>Open the demo learning environment to explore it. You do not need an account, and nothing leaves your browser.</p>}
        actions={
          <>
            <ButtonLink to={`/demo?next=${encodeURIComponent(pathname)}`}>Enter the demo</ButtonLink>
            <ButtonLink to="/courses" variant="secondary">Explore courses</ButtonLink>
          </>
        }
      />
    </div>
  );
}
