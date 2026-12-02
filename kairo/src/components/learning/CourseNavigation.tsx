import { Link, NavLink } from 'react-router';
import { ArrowLeft, Circle, CircleCheck, CircleDot } from 'lucide-react';
import { ProgressBar } from '@/components/ui/ProgressBar';
import { lessonTypeLabel, pluralise } from '@/lib/format';
import { isLessonComplete, type CourseProgress } from '@/lib/progress';
import type { LearningCourse, StudentState } from '@/types/learning';
import styles from './CourseNavigation.module.css';

interface CourseNavigationProps {
  course: LearningCourse;
  student: StudentState;
  progress: CourseProgress;
  currentLessonId: string;
  onNavigate: () => void;
}

/** Modules and lessons with completion, used in the sidebar and the mobile drawer. */
export function CourseNavigation({ course, student, progress, currentLessonId, onNavigate }: CourseNavigationProps) {
  return (
    <div className={styles.nav}>
      <Link to={`/courses/${course.slug}`} className={styles.back}><ArrowLeft aria-hidden="true" /> Course overview</Link>
      <p className={styles.title}>{course.title}</p>
      <ProgressBar
        size="sm"
        percent={progress.percent}
        label="Course progress"
        detail={`${progress.completedLessons} of ${pluralise(progress.totalLessons, 'lesson')}`}
      />
      <nav aria-label="Lessons">
        <ol className={styles.modules}>
          {course.curriculum.map((mod, i) => {
            const done = mod.lessons.filter((l) => isLessonComplete(student, course.slug, l.id)).length;
            return (
              <li key={mod.title}>
                <p className={styles.module}>
                  <span>{i + 1}. {mod.title}</span>
                  <span className={styles.count}><span className="visually-hidden">Completed </span>{done}/{mod.lessons.length}</span>
                </p>
                <ul className={styles.lessons}>
                  {mod.lessons.map((lesson) => {
                    const complete = isLessonComplete(student, course.slug, lesson.id);
                    const current = lesson.id === currentLessonId;
                    const Icon = complete ? CircleCheck : current ? CircleDot : Circle;
                    return (
                      <li key={lesson.id}>
                        {/* NavLink sets aria-current="page" on the open lesson. */}
                        <NavLink
                          to={`/learn/${course.slug}/${lesson.id}`}
                          onClick={onNavigate}
                          className={`${styles.lesson} ${current ? styles.current : ''} ${complete ? styles.complete : ''}`}
                        >
                          <Icon aria-hidden="true" />
                          <span className={styles.text}>
                            <span>{lesson.title}</span>
                            <span className={styles.meta}>{lessonTypeLabel[lesson.type]} · {lesson.minutes} min</span>
                          </span>
                          {complete && <span className="visually-hidden">(completed)</span>}
                        </NavLink>
                      </li>
                    );
                  })}
                </ul>
              </li>
            );
          })}
        </ol>
      </nav>
    </div>
  );
}
