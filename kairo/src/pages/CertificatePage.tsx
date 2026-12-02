import { useParams } from 'react-router';
import { ArrowLeft, Award, Printer } from 'lucide-react';
import { Logo } from '@/components/brand/Logo';
import { Button, ButtonLink } from '@/components/ui/Button';
import { EmptyState } from '@/components/ui/EmptyState';
import { useStudent } from '@/hooks/useStudent';
import { useDocumentTitle } from '@/hooks/useDocumentTitle';
import { formatDate } from '@/lib/format';
import styles from './CertificatePage.module.css';

export function CertificatePage() {
  const { reference } = useParams();
  const certificate = useStudent().certificates.find((c) => c.reference === reference);
  useDocumentTitle(certificate ? `${certificate.courseTitle} certificate` : 'Certificate not found');

  if (!certificate) {
    return (
      <div className="container" style={{ paddingBlock: 'var(--sp-section)' }}>
        <EmptyState
          headingLevel="h1"
          icon={<Award />}
          title="We couldn’t find that certificate"
          description={<p>It may belong to a different demo student, or the demo may have been reset.</p>}
          actions={<ButtonLink to="/certificates">See my certificates</ButtonLink>}
        />
      </div>
    );
  }

  return (
    <div className={`container ${styles.page}`}>
      <div className={styles.toolbar}>
        <ButtonLink to="/certificates" variant="ghost" size="sm" iconStart={<ArrowLeft aria-hidden="true" />}>All certificates</ButtonLink>
        <Button size="sm" iconStart={<Printer aria-hidden="true" />} onClick={() => window.print()}>Print certificate</Button>
      </div>

      <article className={styles.sheet} aria-labelledby="certificate-title">
        <div className={styles.frame}>
          <Logo withTagline size="lg" className={styles.logo} />
          <h1 id="certificate-title" className={styles.title}>Certificate of Completion</h1>
          <p className={styles.lead}>This certificate is presented to</p>
          <p className={styles.name}>{certificate.studentName}</p>
          <p className={styles.lead}>for completing every lesson and assessment in the KAIRO course</p>
          <p className={styles.course}>{certificate.courseTitle}</p>
          <dl className={styles.details}>
            <div><dt>Completed on</dt><dd>{formatDate(certificate.issuedAt)}</dd></div>
            <div><dt>Certificate reference</dt><dd className={styles.mono}>{certificate.reference}</dd></div>
            <div><dt>Issued by</dt><dd>KAIRO learning platform</dd></div>
          </dl>
          <p className={styles.small}>
            Platform-issued certificate of completion. It is not an accredited qualification. Issued in the KAIRO demo
            environment; the reference cannot be verified yet.
          </p>
        </div>
      </article>
    </div>
  );
}
