import { Compass } from 'lucide-react';
import { ButtonLink } from '@/components/ui/Button';
import { EmptyState } from '@/components/ui/EmptyState';
import { useDocumentTitle } from '@/hooks/useDocumentTitle';

export function NotFoundPage() {
  useDocumentTitle('Page not found');
  return (
    <div className="container" style={{ paddingBlock: 'var(--sp-section)' }}>
      <EmptyState
        headingLevel="h1"
        icon={<Compass />}
        title="We couldn’t find that page"
        description={<p>The link may be old or mistyped. Let’s get you back on track.</p>}
        actions={
          <>
            <ButtonLink to="/">Go to the homepage</ButtonLink>
            <ButtonLink to="/courses" variant="secondary">Explore courses</ButtonLink>
          </>
        }
      />
    </div>
  );
}
