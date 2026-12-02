import { BookOpenText } from 'lucide-react';
import { PageHeader } from '@/components/layout/PageHeader';
import { CourseProgressCard } from '@/components/student/CourseProgressCard';
import { ButtonLink } from '@/components/ui/Button';
import { EmptyState } from '@/components/ui/EmptyState';
import { ProgressBar } from '@/components/ui/ProgressBar';
import { useStudent } from '@/hooks/useStudent';
import { useDocumentTitle } from '@/hooks/useDocumentTitle';
import { pluralise } from '@/lib/format';
import { enrolledCourses, overallProgress, type ProgressStatus } from '@/lib/progress';
import styles from './MyLearningPage.module.css';

const groups: { status: ProgressStatus; title: string }[] = [
  { status: 'in-progress', title: 'In progress' },
  { status: 'not-started', title: 'Not started yet' },
  { status: 'completed', title: 'Completed' },
];

export function MyLearningPage() {
  useDocumentTitle('My Learning');
  const student = useStudent();
  const enrolled = enrolledCourses(student);
  const overall = overallProgress(student);

  return (
    <>
      <PageHeader eyebrow="// my learning" title="My Learning" description="Every course you have joined, and where you are in each one.">
        {enrolled.length > 0 && (
          <div className={styles.overall}>
            <ProgressBar
              percent={overall.percent}
              label="Overall learning progress"
              detail={`${overall.completedLessons} lessons done, ${overall.remainingLessons} to go`}
            />
          </div>
        )}
      </PageHeader>
      <div className={`container ${styles.body}`}>
        {enrolled.length === 0 ? (
          <EmptyState
            icon={<BookOpenText />}
            title="You have not joined a course yet"
            description={<p>Choose a learning path or a course, and it will appear here with your progress.</p>}
            actions={
              <>
                <ButtonLink to="/paths">See learning paths</ButtonLink>
                <ButtonLink to="/courses" variant="secondary">Explore courses</ButtonLink>
              </>
            }
          />
        ) : (
          groups.map(({ status, title }) => {
            const items = enrolled.filter((e) => e.progress.status === status);
            if (items.length === 0) return null;
            return (
              <section key={status} aria-labelledby={`group-${status}`}>
                <h2 id={`group-${status}`} className={styles.heading}>
                  {title} <span className={styles.count}>{pluralise(items.length, 'course')}</span>
                </h2>
                <ul className={styles.grid}>
                  {items.map((item) => <li key={item.course.slug}><CourseProgressCard {...item} /></li>)}
                </ul>
              </section>
            );
          })
        )}
      </div>
    </>
  );
}
