import type { CourseWithMeta } from '@/types/catalog';
import { CourseCardSkeleton } from '@/components/ui/Skeleton';
import { CourseCard } from './CourseCard';
import styles from './CourseGrid.module.css';

export function CourseGrid({ courses, headingLevel }: { courses: CourseWithMeta[]; headingLevel?: 'h2' | 'h3' }) {
  return (
    <ul className={styles.grid}>
      {courses.map((course) => (
        <li key={course.slug}>
          <CourseCard course={course} headingLevel={headingLevel} />
        </li>
      ))}
    </ul>
  );
}

export function CourseGridSkeleton({ count = 6 }: { count?: number }) {
  return (
    <ul className={styles.grid} aria-hidden="true">
      {Array.from({ length: count }, (_, i) => (
        <li key={i}><CourseCardSkeleton /></li>
      ))}
    </ul>
  );
}
