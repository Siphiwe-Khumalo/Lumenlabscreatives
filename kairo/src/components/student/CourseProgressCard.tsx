import { Link } from 'react-router';
import { ArrowRight, Award, Play } from 'lucide-react';
import { ButtonLink } from '@/components/ui/Button';
import { CategoryIcon } from '@/components/ui/CategoryIcon';
import { ProgressBar } from '@/components/ui/ProgressBar';
import { StatusBadge } from '@/components/ui/StatusBadge';
import { pluralise } from '@/lib/format';
import type { EnrolledCourse } from '@/lib/progress';
import styles from './CourseProgressCard.module.css';

/** An enrolled course with its live progress and the most useful next action. */
export function CourseProgressCard({ course, progress }: EnrolledCourse) {
  const done = progress.status === 'completed';
  return (
    <article className={`${styles.card} tone-${course.categoryInfo.tone}`}>
      <div className={styles.head}>
        <span className={styles.icon}><CategoryIcon id={course.category} /></span>
        <StatusBadge status={progress.status} />
      </div>
      <h3 className={styles.title}><Link to={`/courses/${course.slug}`}>{course.title}</Link></h3>
      <ProgressBar
        size="sm"
        percent={progress.percent}
        label={`${course.title} progress`}
        detail={`${progress.completedLessons} of ${pluralise(progress.totalLessons, 'lesson')}`}
      />
      <p className={styles.meta}>
        {done
          ? `Quizzes passed: ${progress.quizzesPassed} of ${progress.totalQuizzes}`
          : `Next: ${progress.resumeLesson.title}`}
      </p>
      <div className={styles.actions}>
        {done ? (
          <>
            {progress.certificate && (
              <ButtonLink to={`/certificates/${progress.certificate.reference}`} size="sm" iconStart={<Award aria-hidden="true" />}>
                View certificate
              </ButtonLink>
            )}
            <ButtonLink to={`/learn/${course.slug}`} size="sm" variant="secondary">Review</ButtonLink>
          </>
        ) : (
          <ButtonLink
            to={`/learn/${course.slug}`}
            size="sm"
            iconStart={progress.status === 'not-started' ? <Play aria-hidden="true" /> : undefined}
            iconEnd={progress.status === 'in-progress' ? <ArrowRight aria-hidden="true" /> : undefined}
            aria-label={`${progress.status === 'not-started' ? 'Start' : 'Continue'} ${course.title}`}
          >
            {progress.status === 'not-started' ? 'Start' : 'Continue'}
          </ButtonLink>
        )}
      </div>
    </article>
  );
}
