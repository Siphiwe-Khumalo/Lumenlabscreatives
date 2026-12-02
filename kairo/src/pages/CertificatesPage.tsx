import { Award, Info } from 'lucide-react';
import { Link } from 'react-router';
import { PageHeader } from '@/components/layout/PageHeader';
import { ButtonLink } from '@/components/ui/Button';
import { EmptyState } from '@/components/ui/EmptyState';
import { useStudent } from '@/hooks/useStudent';
import { useDocumentTitle } from '@/hooks/useDocumentTitle';
import { formatDate } from '@/lib/format';
import styles from './CertificatesPage.module.css';

export function CertificatesPage() {
  useDocumentTitle('Certificates');
  const { certificates } = useStudent();
  const newestFirst = [...certificates].sort((a, b) => b.issuedAt.localeCompare(a.issuedAt));

  return (
    <>
      <PageHeader eyebrow="// certificates" title="Certificates of completion" description="Complete every lesson in a course to earn its certificate." />
      <div className={`container ${styles.body}`}>
        <p className={styles.notice}>
          <Info aria-hidden="true" />
          KAIRO certificates are issued by the platform to mark completion. They are not accredited qualifications.
        </p>
        {newestFirst.length === 0 ? (
          <EmptyState
            icon={<Award />}
            title="Your first certificate is waiting"
            description={<p>Finish all the lessons in a course, and your certificate will appear here to view and print.</p>}
            actions={
              <>
                <ButtonLink to="/my-learning">Go to My Learning</ButtonLink>
                <ButtonLink to="/courses" variant="secondary">Explore courses</ButtonLink>
              </>
            }
          />
        ) : (
          <ul className={styles.grid}>
            {newestFirst.map((certificate) => (
              <li key={certificate.reference} className={styles.card}>
                <span className={styles.icon}><Award aria-hidden="true" /></span>
                <h2 className={styles.title}>
                  <Link to={`/certificates/${certificate.reference}`}>{certificate.courseTitle}</Link>
                </h2>
                <p>Completed {formatDate(certificate.issuedAt)}</p>
                <p className={styles.reference}>{certificate.reference}</p>
                <ButtonLink to={`/certificates/${certificate.reference}`} size="sm" aria-label={`View certificate for ${certificate.courseTitle}`}>
                  View and print
                </ButtonLink>
              </li>
            ))}
          </ul>
        )}
      </div>
    </>
  );
}
