import { Link } from 'react-router';
import { ArrowRight, Award, BookOpenText, CircleCheck, CircleDot, Compass, GraduationCap, ListChecks, Route } from 'lucide-react';
import { ActivityChart } from '@/components/student/ActivityChart';
import { CourseProgressCard } from '@/components/student/CourseProgressCard';
import { PathCard } from '@/components/course/PathCard';
import { initials } from '@/components/course/InstructorChip';
import { ButtonLink } from '@/components/ui/Button';
import { EmptyState } from '@/components/ui/EmptyState';
import { ProgressBar } from '@/components/ui/ProgressBar';
import { useStudent } from '@/hooks/useStudent';
import { useDocumentTitle } from '@/hooks/useDocumentTitle';
import { allPaths } from '@/lib/catalog';
import { formatDate, formatDaysAgo, pluralise } from '@/lib/format';
import { activityByDay, enrolledCourses, overallProgress, pathProgress, recentLessons } from '@/lib/progress';
import styles from './DashboardPage.module.css';

const ACTIVITY_DAYS = 14;

export function DashboardPage() {
  useDocumentTitle('Dashboard');
  const student = useStudent();
  const enrolled = enrolledCourses(student);
  const overall = overallProgress(student);
  const active = enrolled.filter((e) => e.progress.status !== 'completed');
  const completed = enrolled.filter((e) => e.progress.status === 'completed');
  const recent = recentLessons(student, 5);
  const current = active[0];
  const firstName = student.profile.name.split(' ')[0];

  // Paths already under way come first; finished paths are left out.
  const recommended = allPaths
    .map((path) => ({ path, progress: pathProgress(student, path) }))
    .filter(({ progress }) => progress.status !== 'completed')
    .sort((a, b) => b.progress.percent - a.progress.percent)
    .slice(0, 3);

  return (
    <>
      <section className={styles.welcome}>
        <div className={`container ${styles.welcomeGrid}`}>
          <div className={styles.welcomeText}>
            <p className="eyebrow">// dashboard</p>
            <h1 className={styles.title}>{enrolled.length > 0 ? `Welcome back, ${firstName}` : `Welcome, ${firstName}`}</h1>
            <p className={styles.lead}>{encouragement(overall.completedLessons, overall.remainingLessons, enrolled.length)}</p>
          </div>
          <div className={styles.profile}>
            <span className={styles.avatar} aria-hidden="true">{initials(student.profile.name)}</span>
            <div>
              <p className={styles.profileName}>{student.profile.name}</p>
              <p>Goal: {student.profile.goal}</p>
              <p>Learning since {formatDate(student.profile.joinedAt)}</p>
              <Link to="/profile">View profile</Link>
            </div>
          </div>
        </div>
      </section>

      <div className={`container ${styles.body}`}>
        {current ? (
          <section className={`${styles.resume} tone-${current.course.categoryInfo.tone}`} aria-labelledby="resume-title">
            <div className={styles.resumeText}>
              <p className={styles.resumeLabel}>{current.progress.status === 'in-progress' ? 'Pick up where you left off' : 'Ready when you are'}</p>
              <h2 id="resume-title" className={styles.resumeTitle}>{current.progress.resumeLesson.title}</h2>
              <p>{current.course.title}</p>
              <ProgressBar
                percent={current.progress.percent}
                label={`${current.course.title} progress`}
                detail={`${pluralise(current.progress.remainingLessons, 'lesson')} to go`}
              />
            </div>
            <ButtonLink to={`/learn/${current.course.slug}`} size="lg" iconEnd={<ArrowRight aria-hidden="true" />}>
              {current.progress.status === 'in-progress' ? 'Continue learning' : 'Start learning'}
            </ButtonLink>
          </section>
        ) : (
          <EmptyState
            icon={<Compass />}
            title={enrolled.length > 0 ? 'You have finished everything you started' : 'Choose your first course'}
            description={<p>{enrolled.length > 0 ? 'Well done. Pick the next course when you are ready.' : 'Follow a learning path, or pick any course with lessons ready.'}</p>}
            actions={
              <>
                <ButtonLink to="/paths">See learning paths</ButtonLink>
                <ButtonLink to="/courses" variant="secondary">Explore courses</ButtonLink>
              </>
            }
          />
        )}

        <section aria-labelledby="overall-title" className={styles.card}>
          <h2 id="overall-title" className={styles.heading}>Overall progress</h2>
          <ProgressBar
            percent={overall.percent}
            label="Overall learning progress"
            detail={`${overall.completedLessons} of ${pluralise(overall.totalLessons, 'lesson')} in your courses`}
          />
          <dl className={styles.stats}>
            <div><dt><ListChecks aria-hidden="true" /> Lessons left</dt><dd>{overall.remainingLessons}</dd></div>
            <div><dt><CircleCheck aria-hidden="true" /> Quizzes passed</dt><dd>{overall.quizzesPassed}</dd></div>
            <div><dt><GraduationCap aria-hidden="true" /> Courses completed</dt><dd>{overall.completedCourses}</dd></div>
            <div><dt><Award aria-hidden="true" /> Certificates</dt><dd>{overall.certificates}</dd></div>
          </dl>
        </section>

        {active.length > 0 && (
          <section aria-labelledby="progress-title">
            <div className={styles.sectionHead}>
              <h2 id="progress-title" className={styles.heading}>Courses in progress</h2>
              <Link to="/my-learning">All my learning</Link>
            </div>
            <ul className={styles.grid}>
              {active.slice(0, 3).map((item) => <li key={item.course.slug}><CourseProgressCard {...item} /></li>)}
            </ul>
          </section>
        )}

        <div className={styles.twoCol}>
          <section aria-labelledby="recent-title" className={styles.card}>
            <h2 id="recent-title" className={styles.heading}>Recently opened lessons</h2>
            {recent.length === 0 ? (
              <p className={styles.muted}>Lessons you open will appear here.</p>
            ) : (
              <ul className={styles.recent}>
                {recent.map(({ course, lesson, openedAt, completed: done }) => (
                  <li key={`${course.slug}/${lesson.id}`}>
                    <Link to={`/learn/${course.slug}/${lesson.id}`}>
                      {done ? <CircleCheck aria-label="Completed" className={styles.done} /> : <CircleDot aria-label="Not completed yet" />}
                      <span>
                        <strong>{lesson.title}</strong>
                        <span>{course.title}</span>
                      </span>
                      <span className={styles.when}>{formatDaysAgo(openedAt)}</span>
                    </Link>
                  </li>
                ))}
              </ul>
            )}
          </section>

          <section aria-labelledby="activity-title" className={styles.card}>
            <h2 id="activity-title" className={styles.heading}>Learning activity</h2>
            <ActivityChart days={activityByDay(student, ACTIVITY_DAYS)} />
          </section>
        </div>

        {completed.length > 0 && (
          <section aria-labelledby="completed-title">
            <div className={styles.sectionHead}>
              <h2 id="completed-title" className={styles.heading}>Completed courses</h2>
              <Link to="/certificates">All certificates</Link>
            </div>
            <ul className={styles.grid}>
              {completed.slice(0, 3).map((item) => <li key={item.course.slug}><CourseProgressCard {...item} /></li>)}
            </ul>
          </section>
        )}

        {recommended.length > 0 && (
          <section aria-labelledby="recommended-title">
            <div className={styles.sectionHead}>
              <h2 id="recommended-title" className={styles.heading}>Recommended learning paths</h2>
              <Link to="/paths">All paths</Link>
            </div>
            <ul className={styles.grid}>
              {recommended.map(({ path }) => <li key={path.slug}><PathCard path={path} /></li>)}
            </ul>
          </section>
        )}

        <nav aria-label="Quick links" className={styles.quick}>
          <ButtonLink to="/my-learning" variant="secondary" iconStart={<BookOpenText aria-hidden="true" />}>My Learning</ButtonLink>
          <ButtonLink to="/courses" variant="secondary" iconStart={<Compass aria-hidden="true" />}>Explore Courses</ButtonLink>
          <ButtonLink to="/paths" variant="secondary" iconStart={<Route aria-hidden="true" />}>Learning Paths</ButtonLink>
          <ButtonLink to="/certificates" variant="secondary" iconStart={<Award aria-hidden="true" />}>Certificates</ButtonLink>
        </nav>
      </div>
    </>
  );
}

function encouragement(done: number, remaining: number, enrolled: number): string {
  if (enrolled === 0) return 'Every skill starts with one lesson. Choose a course and take the first step.';
  if (done === 0) return 'You are enrolled and ready. Your first lesson takes only a few minutes.';
  if (remaining === 0) return 'You have finished every lesson in your courses. That is a real achievement.';
  return `You have completed ${pluralise(done, 'lesson')}. Keep going: small steps add up.`;
}
