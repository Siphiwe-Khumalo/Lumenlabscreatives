import { Link } from 'react-router';
import { ArrowRight } from 'lucide-react';
import { CategoryIcon } from '@/components/ui/CategoryIcon';
import { ProgressBar } from '@/components/ui/ProgressBar';
import { useActiveStudent } from '@/hooks/useStudent';
import { formatApproxHours, pluralise } from '@/lib/format';
import { pathProgress } from '@/lib/progress';
import type { PathWithCourses } from '@/lib/catalog';
import styles from './PathCard.module.css';

const VISIBLE_STEPS = 3;

export function PathCard({ path }: { path: PathWithCourses }) {
  const student = useActiveStudent();
  const progress = student && pathProgress(student, path);
  const visible = path.courseList.slice(0, VISIBLE_STEPS);
  const remaining = path.courseList.length - visible.length;

  return (
    <article className={`${styles.card} tone-${path.tone}`}>
      <div className={styles.head}>
        <span className={styles.icon}><CategoryIcon id={path.icon} /></span>
        <p className={styles.meta}>
          {pluralise(path.courseList.length, 'course')} · about {formatApproxHours(path.totalMinutes)}
        </p>
      </div>
      <h3 className={styles.title}>
        <Link to={`/paths/${path.slug}`} className={styles.link}>{path.title}</Link>
      </h3>
      <p className={styles.tagline}>{path.tagline}</p>

      <ol className={styles.steps} aria-label={`Courses in ${path.title}`}>
        {visible.map((course, index) => (
          <li key={course.slug}>
            <span className={styles.stepNo} aria-hidden="true">{String(index + 1).padStart(2, '0')}</span>
            {course.title}
          </li>
        ))}
        {remaining > 0 && <li className={styles.more}>+ {pluralise(remaining, 'more course')}</li>}
      </ol>

      {progress && (
        <ProgressBar size="sm" percent={progress.percent} label={`${path.title} path progress`} detail={`${progress.completedCourses} of ${pluralise(progress.totalCourses, 'course')} completed`} />
      )}

      <span className={styles.cta} aria-hidden="true">
        View path <ArrowRight />
      </span>
    </article>
  );
}
