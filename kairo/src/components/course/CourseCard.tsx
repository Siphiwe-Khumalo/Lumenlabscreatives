import { Link } from 'react-router';
import { ArrowRight, Clock, ListChecks } from 'lucide-react';
import { CourseBadge, LevelBadge } from '@/components/ui/Badge';
import { ProgressBar } from '@/components/ui/ProgressBar';
import { useActiveStudent } from '@/hooks/useStudent';
import { formatApproxHours } from '@/lib/format';
import { findLearningCourse } from '@/lib/learning';
import { courseProgress } from '@/lib/progress';
import type { CourseWithMeta } from '@/types/catalog';
import { CourseCover } from './CourseCover';
import { InstructorChip } from './InstructorChip';
import styles from './CourseCard.module.css';

interface CourseCardProps {
  course: CourseWithMeta;
  /** Heading level for the course title, to keep page outlines correct. */
  headingLevel?: 'h2' | 'h3';
}

export function CourseCard({ course, headingLevel = 'h3' }: CourseCardProps) {
  const Heading = headingLevel;
  const student = useActiveStudent();
  const playable = findLearningCourse(course.slug);
  const progress = playable && student?.enrolments[course.slug] ? courseProgress(student, playable) : null;
  return (
    <article className={`${styles.card} tone-${course.categoryInfo.tone}`}>
      <div className={styles.coverWrap}>
        <CourseCover course={course} />
        <span className={styles.access}>
          <CourseBadge course={course} />
        </span>
      </div>

      <div className={styles.body}>
        <p className={styles.category}>{course.categoryInfo.name}</p>
        <Heading className={styles.title}>
          {/* Stretched link: the whole card is clickable, but only one tab stop. */}
          <Link to={`/courses/${course.slug}`} className={styles.link}>
            {course.title}
          </Link>
        </Heading>
        <p className={styles.summary}>{course.summary}</p>

        <ul className={styles.meta} aria-label="Course details">
          <li><LevelBadge level={course.level} /></li>
          <li>
            <Clock aria-hidden="true" />
            <span className="visually-hidden">Duration: </span>
            {formatApproxHours(course.totalMinutes)}
          </li>
          <li>
            <ListChecks aria-hidden="true" />
            {course.lessonCount} lessons
          </li>
        </ul>
        {progress && (
          <ProgressBar size="sm" percent={progress.percent} label={`${course.title} progress`} detail={`${progress.completedLessons} of ${progress.totalLessons} lessons`} />
        )}
      </div>

      <div className={styles.footer}>
        <InstructorChip instructor={course.instructor} />
        <span className={styles.cta} aria-hidden="true">
          {course.available ? 'View course' : 'Preview'} <ArrowRight />
        </span>
      </div>
    </article>
  );
}
