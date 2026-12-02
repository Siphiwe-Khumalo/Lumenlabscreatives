import { Link, useParams } from 'react-router';
import { ArrowRight, ChevronRight, CircleCheck, Clock, Flag, Route, Target } from 'lucide-react';
import { LevelBadge } from '@/components/ui/Badge';
import { ButtonLink } from '@/components/ui/Button';
import { CategoryIcon } from '@/components/ui/CategoryIcon';
import { EmptyState } from '@/components/ui/EmptyState';
import { ProgressBar } from '@/components/ui/ProgressBar';
import { LoadingAnnouncement, Skeleton } from '@/components/ui/Skeleton';
import { StatusBadge } from '@/components/ui/StatusBadge';
import { useActiveStudent } from '@/hooks/useStudent';
import { useDocumentTitle } from '@/hooks/useDocumentTitle';
import { useResource } from '@/hooks/useResource';
import { findLearningCourse } from '@/lib/learning';
import type { PathWithCourses } from '@/lib/catalog';
import { formatApproxHours, formatDuration, pluralise } from '@/lib/format';
import { courseProgress, pathProgress } from '@/lib/progress';
import { catalogService } from '@/services/catalogService';
import styles from './PathDetailPage.module.css';

export function PathDetailPage() {
  const { slug = '' } = useParams();
  const res = useResource('paths', catalogService.listPaths);

  if (res.status === 'loading') {
    return (
      <div className="container" style={{ paddingBlock: 'var(--sp-12)', display: 'grid', gap: 'var(--sp-4)' }}>
        <LoadingAnnouncement label="Loading learning path" />
        <Skeleton width="50%" height="2.6rem" />
        <Skeleton height="360px" radius="var(--r-lg)" />
      </div>
    );
  }
  const path = res.data?.find((p) => p.slug === slug);
  return path ? <PathDetail path={path} /> : <PathNotFound />;
}

function PathDetail({ path }: { path: PathWithCourses }) {
  useDocumentTitle(`${path.title} path`);
  const student = useActiveStudent();
  const progress = student && pathProgress(student, path);
  const nextSlug = progress ? progress.nextCourse?.slug : path.courseList[0].slug;

  return (
    <article className={`tone-${path.tone}`}>
      <header className={styles.hero}>
        <div className="container">
          <nav aria-label="Breadcrumb" className={styles.breadcrumb}>
            <ol>
              <li><Link to="/paths">Learning Paths</Link></li>
              <li aria-hidden="true"><ChevronRight /></li>
              <li><span aria-current="page">{path.title}</span></li>
            </ol>
          </nav>
          <div className={styles.heroGrid}>
            <div className={styles.heroText}>
              <span className={styles.icon}><CategoryIcon id={path.icon} /></span>
              <h1 className={styles.title}>{path.title}</h1>
              <p className={styles.tagline}>{path.tagline}</p>
              <p>{path.description}</p>
              <ul className={styles.facts} aria-label="Path facts">
                <li><Flag aria-hidden="true" /> {pluralise(path.courseList.length, 'course')}</li>
                <li><Clock aria-hidden="true" /> About {formatApproxHours(path.totalMinutes)}</li>
              </ul>
            </div>
            <div className={styles.panel}>
              {progress ? (
                <>
                  <div className={styles.panelHead}>
                    <h2 className={styles.panelTitle}>Your progress</h2>
                    <StatusBadge status={progress.status} />
                  </div>
                  <ProgressBar
                    percent={progress.percent}
                    label={`${path.title} path progress`}
                    detail={`${progress.completedLessons} of ${pluralise(progress.totalLessons, 'lesson')}`}
                  />
                  <p>{progress.completedCourses} of {pluralise(progress.totalCourses, 'course')} completed</p>
                </>
              ) : (
                <>
                  <h2 className={styles.panelTitle}>Track your progress</h2>
                  <p>Open the student demo to follow this path and see your progress. No account is needed.</p>
                </>
              )}
              {!progress ? (
                <ButtonLink to={`/demo?next=${encodeURIComponent(`/paths/${path.slug}`)}`} block iconEnd={<ArrowRight aria-hidden="true" />}>Enter the demo</ButtonLink>
              ) : progress.nextCourse ? (
                <ButtonLink to={student.enrolments[progress.nextCourse.slug] ? `/learn/${progress.nextCourse.slug}` : `/courses/${progress.nextCourse.slug}`} block iconEnd={<ArrowRight aria-hidden="true" />}>
                  {progress.status === 'not-started' ? 'Start with course 1' : `Continue: ${progress.nextCourse.title}`}
                </ButtonLink>
              ) : (
                <p className={styles.allDone}><CircleCheck aria-hidden="true" /> You have completed this path.</p>
              )}
            </div>
          </div>
        </div>
      </header>

      <div className={`container ${styles.body}`}>
        <section aria-labelledby="sequence-title">
          <h2 id="sequence-title" className={styles.heading}>Course sequence</h2>
          <ol className={styles.courses}>
            {path.courseList.map((course, index) => {
              const playable = findLearningCourse(course.slug);
              const own = student && playable ? courseProgress(student, playable) : null;
              const isNext = course.slug === nextSlug;
              return (
                <li key={course.slug} className={`${styles.course} ${isNext ? styles.next : ''}`}>
                  <span className={`${styles.number} ${own?.status === 'completed' ? styles.numberDone : ''}`} aria-hidden="true">
                    {own?.status === 'completed' ? <CircleCheck /> : index + 1}
                  </span>
                  <div className={styles.courseBody}>
                    <div className={styles.courseHead}>
                      <h3><Link to={`/courses/${course.slug}`}><span className="visually-hidden">Course {index + 1}: </span>{course.title}</Link></h3>
                      {own && <StatusBadge status={own.status} />}
                    </div>
                    <p>{course.summary}</p>
                    <p className={styles.courseMeta}>
                      <LevelBadge level={course.level} />
                      <span>{pluralise(course.lessonCount, 'lesson')}</span>
                      <span>{formatDuration(course.totalMinutes)}</span>
                    </p>
                    {own?.enrolled && <ProgressBar size="sm" percent={own.percent} label={`${course.title} progress`} detail={`${own.completedLessons} of ${own.totalLessons} lessons`} />}
                    <div>
                      <ButtonLink
                        to={own?.enrolled ? `/learn/${course.slug}` : `/courses/${course.slug}`}
                        size="sm"
                        variant={isNext ? 'primary' : 'secondary'}
                        aria-label={`${own?.enrolled ? (own.status === 'completed' ? 'Review' : 'Continue') : 'View'} ${course.title}`}
                      >
                        {own?.enrolled ? (own.status === 'completed' ? 'Review' : 'Continue') : 'View course'}
                      </ButtonLink>
                    </div>
                  </div>
                </li>
              );
            })}
          </ol>
        </section>

        <aside className={styles.side} aria-label="What you will gain">
          <section>
            <h2 className={styles.sideTitle}>Skills you’ll develop</h2>
            <ul className={styles.skills}>{path.skills.map((skill) => <li key={skill}>{skill}</li>)}</ul>
          </section>
          <section className={styles.outcome}>
            <Target aria-hidden="true" />
            <p><strong>By the end:</strong> {path.outcome}</p>
          </section>
        </aside>
      </div>
    </article>
  );
}

function PathNotFound() {
  useDocumentTitle('Learning path not found');
  return (
    <div className="container" style={{ paddingBlock: 'var(--sp-section)' }}>
      <EmptyState
        headingLevel="h1"
        icon={<Route />}
        title="We couldn’t find that learning path"
        description={<p>It may have been renamed or the link may be incorrect.</p>}
        actions={<ButtonLink to="/paths">See all learning paths</ButtonLink>}
      />
    </div>
  );
}
