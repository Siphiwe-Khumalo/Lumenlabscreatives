import { useEffect } from 'react';
import { Link, useLocation } from 'react-router';
import { ArrowRight, Clock, Flag, Target } from 'lucide-react';
import { PageHeader } from '@/components/layout/PageHeader';
import { AccessBadge, LevelBadge } from '@/components/ui/Badge';
import { ButtonLink } from '@/components/ui/Button';
import { CategoryIcon } from '@/components/ui/CategoryIcon';
import { ProgressBar } from '@/components/ui/ProgressBar';
import { StatusBadge } from '@/components/ui/StatusBadge';
import { LoadingAnnouncement, Skeleton } from '@/components/ui/Skeleton';
import { useActiveStudent } from '@/hooks/useStudent';
import { useResource } from '@/hooks/useResource';
import { useDocumentTitle } from '@/hooks/useDocumentTitle';
import { formatApproxHours, formatDuration, pluralise } from '@/lib/format';
import { findLearningCourse } from '@/lib/learning';
import { courseProgress, pathProgress } from '@/lib/progress';
import { catalogService } from '@/services/catalogService';
import styles from './PathsPage.module.css';

export function PathsPage() {
  useDocumentTitle('Learning Paths');
  const res = useResource('paths', catalogService.listPaths);
  const { hash } = useLocation();
  const student = useActiveStudent();

  // Deep links such as /paths#become-a-web-developer: scroll once the paths have rendered.
  useEffect(() => {
    if (res.status === 'success' && hash) document.getElementById(hash.slice(1))?.scrollIntoView();
  }, [res.status, hash]);

  return (
    <>
      <PageHeader
        eyebrow="// learning paths"
        title="Structured journeys, one course at a time"
        description="Not sure what to learn next? Each path puts courses in a deliberate order, so every course builds on the one before."
      >
        {res.status === 'success' && (
          <nav aria-label="Jump to a path" className={styles.jump}>
            <ul>
              {res.data.map((p) => (
                <li key={p.slug}>
                  <a href={`#${p.slug}`} className={`${styles.jumpLink} tone-${p.tone}`}>
                    <CategoryIcon id={p.icon} /> {p.title}
                  </a>
                </li>
              ))}
            </ul>
          </nav>
        )}
      </PageHeader>

      <div className={`container ${styles.list}`}>
        {res.status !== 'success' ? (
          <>
            <LoadingAnnouncement label="Loading learning paths" />
            {Array.from({ length: 2 }, (_, i) => <Skeleton key={i} height="420px" radius="var(--r-lg)" />)}
          </>
        ) : (
          res.data.map((path) => {
            const progress = student && pathProgress(student, path);
            return (
            <section key={path.slug} id={path.slug} className={`${styles.path} tone-${path.tone}`} aria-labelledby={`${path.slug}-title`}>
              <div className={styles.intro}>
                <span className={styles.icon}><CategoryIcon id={path.icon} /></span>
                <h2 id={`${path.slug}-title`} className={styles.title}>{path.title}</h2>
                <p className={styles.tagline}>{path.tagline}</p>
                <p className={styles.description}>{path.description}</p>
                <ul className={styles.meta}>
                  <li><Flag aria-hidden="true" /> {pluralise(path.courseList.length, 'course')}</li>
                  <li><Clock aria-hidden="true" /> About {formatApproxHours(path.totalMinutes)}</li>
                </ul>
                <div className={styles.outcome}>
                  <Target aria-hidden="true" />
                  <p><strong>By the end:</strong> {path.outcome}</p>
                </div>
                {progress && (
                  <>
                    <StatusBadge status={progress.status} />
                    <ProgressBar
                      percent={progress.percent}
                      label={`${path.title} path progress`}
                      detail={`${progress.completedCourses} of ${pluralise(progress.totalCourses, 'course')} completed`}
                    />
                  </>
                )}
                <ButtonLink to={`/paths/${path.slug}`} iconEnd={<ArrowRight aria-hidden="true" />} aria-label={`Open the ${path.title} path`}>
                  Open learning path
                </ButtonLink>
              </div>

              <ol className={styles.timeline} aria-label={`Courses in ${path.title}, in order`}>
                {path.courseList.map((course, index) => {
                  const playable = findLearningCourse(course.slug);
                  const own = student && playable ? courseProgress(student, playable) : null;
                  return (
                  <li key={course.slug} className={styles.step}>
                    <span className={styles.stepNo} aria-hidden="true">{index + 1}</span>
                    <div className={styles.stepCard}>
                      <h3 className={styles.stepTitle}>
                        <Link to={`/courses/${course.slug}`} className={styles.stepLink}>
                          <span className="visually-hidden">Course {index + 1}: </span>
                          {course.title}
                        </Link>
                      </h3>
                      <p className={styles.stepSummary}>{course.summary}</p>
                      <div className={styles.stepMeta}>
                        <LevelBadge level={course.level} />
                        <span>{formatDuration(course.totalMinutes)}</span>
                        {own ? <StatusBadge status={own.status} /> : <AccessBadge access={course.access} />}
                      </div>
                    </div>
                  </li>
                  );
                })}
              </ol>
            </section>
            );
          })
        )}
      </div>
    </>
  );
}
