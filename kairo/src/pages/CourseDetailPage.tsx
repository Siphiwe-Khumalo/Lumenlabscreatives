import { useEffect, useRef, useState } from 'react';
import { Link, Navigate, useNavigate, useParams } from 'react-router';
import { ArrowRight, BookX, ChevronRight, CircleCheck, Clock, Layers, ListChecks, Route, UserRound } from 'lucide-react';
import { Badge, CourseBadge, LevelBadge } from '@/components/ui/Badge';
import { ButtonLink } from '@/components/ui/Button';
import { EmptyState } from '@/components/ui/EmptyState';
import { LoadingAnnouncement, Skeleton } from '@/components/ui/Skeleton';
import { CourseCover } from '@/components/course/CourseCover';
import { CourseGrid } from '@/components/course/CourseGrid';
import { Curriculum } from '@/components/course/Curriculum';
import { EnrolDialog, EnrolPanel } from '@/components/course/EnrolPanel';
import { enrolmentService, type EnrolmentOutcome } from '@/services/enrolmentService';
import { movedCourses } from '@/data/courses';
import { useActiveStudent } from '@/hooks/useStudent';
import { useResource } from '@/hooks/useResource';
import { useDocumentTitle } from '@/hooks/useDocumentTitle';
import { allCourses, pathsContaining } from '@/lib/catalog';
import { findLearningCourse } from '@/lib/learning';
import { formatDuration, pluralise } from '@/lib/format';
import { courseProgress } from '@/lib/progress';
import { catalogService } from '@/services/catalogService';
import type { CourseWithMeta } from '@/types/catalog';
import styles from './CourseDetailPage.module.css';

export function CourseDetailPage() {
  const { slug = '' } = useParams();
  const res = useResource(`course:${slug}`, () => catalogService.getCourse(slug));

  if (movedCourses[slug]) return <Navigate to={`/courses/${movedCourses[slug]}`} replace />;
  if (res.status === 'loading') return <DetailSkeleton />;

  if (res.status === 'error' || !res.data) {
    return <CourseNotFound />;
  }
  return <CourseDetail course={res.data} />;
}

function CourseDetail({ course }: { course: CourseWithMeta }) {
  useDocumentTitle(course.title);
  const related = allCourses.filter((c) => c.available && c.category === course.category && c.slug !== course.slug).slice(0, 3);
  const paths = pathsContaining(course.slug);
  const tone = `tone-${course.categoryInfo.tone}`;

  // Progress appears once the demo student has joined a course with lessons.
  const navigate = useNavigate();
  const student = useActiveStudent();
  const playable = findLearningCourse(course.slug);
  const enrolledStudent = student && student.enrolments[course.slug] ? student : null;
  const progress = playable && enrolledStudent ? courseProgress(enrolledStudent, playable) : undefined;

  const [outcome, setOutcome] = useState<EnrolmentOutcome | null>(null);
  const [enrolling, setEnrolling] = useState(false);
  const enrol = async () => {
    setEnrolling(true);
    try {
      const result = await enrolmentService.requestEnrolment(course);
      if (result.status === 'enrolled') navigate(`/learn/${result.courseSlug}`);
      else setOutcome(result);
    } finally {
      setEnrolling(false);
    }
  };

  // The fixed mobile bar only appears once the main enrol panel is off-screen.
  const asideRef = useRef<HTMLElement>(null);
  const [panelVisible, setPanelVisible] = useState(true);
  useEffect(() => {
    const el = asideRef.current;
    if (!el) return;
    const observer = new IntersectionObserver(([entry]) => setPanelVisible(entry.isIntersecting));
    observer.observe(el);
    return () => observer.disconnect();
  }, []);

  return (
    <article className={tone}>
      {/* ------------------------------------------------------------ Hero */}
      <header className={styles.hero}>
        <div className="container">
          <nav aria-label="Breadcrumb" className={styles.breadcrumb}>
            <ol>
              <li><Link to="/courses">Explore Courses</Link></li>
              <li aria-hidden="true"><ChevronRight /></li>
              <li><Link to={`/courses?category=${course.category}`}>{course.categoryInfo.name}</Link></li>
              <li aria-hidden="true"><ChevronRight /></li>
              <li><span aria-current="page">{course.title}</span></li>
            </ol>
          </nav>

          <div className={styles.heroGrid}>
            <div className={styles.heroText}>
              <div className={styles.badges}>
                <Badge tone={course.categoryInfo.tone}>{course.categoryInfo.name}</Badge>
                <CourseBadge course={course} />
              </div>
              <h1 className={styles.title}>{course.title}</h1>
              <p className={styles.summary}>{course.summary}</p>
              <ul className={styles.facts} aria-label="Course facts">
                <li><LevelBadge level={course.level} /></li>
                <li><Clock aria-hidden="true" /> {formatDuration(course.totalMinutes)}</li>
                <li><ListChecks aria-hidden="true" /> {pluralise(course.lessonCount, 'lesson')}</li>
                <li><Layers aria-hidden="true" /> {pluralise(course.curriculum.length, 'module')}</li>
              </ul>
              <p className={styles.instructorLine}>
                <UserRound aria-hidden="true" /> Instructor: <strong>To be announced</strong>
              </p>
            </div>
            <div className={styles.heroCover}>
              <CourseCover course={course} size="hero" />
            </div>
          </div>
        </div>
      </header>

      {/* ------------------------------------------------------------ Body */}
      <div className={`container ${styles.body}`}>
        <div className={styles.main}>
          <section aria-labelledby="about-title" className={styles.block}>
            <h2 id="about-title" className={styles.blockTitle}>About this course</h2>
            <p className={styles.description}>{course.description}</p>
          </section>

          <section aria-labelledby="objectives-title" className={styles.block}>
            <h2 id="objectives-title" className={styles.blockTitle}>What you’ll learn</h2>
            <ul className={styles.objectives}>
              {course.objectives.map((o) => (
                <li key={o}><CircleCheck aria-hidden="true" /> {o}</li>
              ))}
            </ul>
          </section>

          <section aria-labelledby="skills-title" className={styles.block}>
            <h2 id="skills-title" className={styles.blockTitle}>Skills you’ll gain</h2>
            <ul className={styles.skills}>
              {course.skills.map((s) => <li key={s}>{s}</li>)}
            </ul>
          </section>

          <section id="curriculum" aria-labelledby="curriculum-title" className={styles.block}>
            <h2 id="curriculum-title" className={styles.blockTitle}>{course.available ? 'Course curriculum' : 'Planned curriculum'}</h2>
            <Curriculum
              modules={course.curriculum}
              learner={playable && enrolledStudent ? { courseSlug: course.slug, student: enrolledStudent } : undefined}
            />
          </section>

          <section aria-labelledby="req-title" className={styles.block}>
            <h2 id="req-title" className={styles.blockTitle}>Before you start</h2>
            <ul className={styles.requirements}>
              {course.prerequisites.map((p) => <li key={p}>{p}</li>)}
            </ul>
          </section>

          <section aria-labelledby="instructor-title" className={styles.block}>
            <h2 id="instructor-title" className={styles.blockTitle}>Your instructor</h2>
            <div className={styles.instructor}>
              <span className={styles.avatar} aria-hidden="true"><UserRound /></span>
              <div>
                <p className={styles.instructorName}>
                  {course.instructor.name}
                  {course.instructor.isPlaceholder && <Badge tone="placeholder">Placeholder</Badge>}
                </p>
                <p className={styles.instructorRole}>{course.instructor.role} instructor</p>
                <p className={styles.instructorBio}>{course.instructor.bio}</p>
              </div>
            </div>
          </section>

          {paths.length > 0 && (
            <section aria-labelledby="paths-title" className={styles.block}>
              <h2 id="paths-title" className={styles.blockTitle}>Part of these learning paths</h2>
              <ul className={styles.pathLinks}>
                {paths.map((p) => {
                  const step = p.courses.indexOf(course.slug) + 1;
                  return (
                    <li key={p.slug}>
                      <Link to={`/paths/${p.slug}`} className={`${styles.pathLink} tone-${p.tone}`}>
                        <Route aria-hidden="true" />
                        <span>
                          <strong>{p.title}</strong>
                          <span className={styles.pathStep}>Course {step} of {p.courses.length}</span>
                        </span>
                        <ArrowRight aria-hidden="true" className={styles.pathArrow} />
                      </Link>
                    </li>
                  );
                })}
              </ul>
            </section>
          )}
        </div>

        <aside ref={asideRef} className={styles.aside} aria-label="Enrolment">
          <div className={styles.sticky}>
            <EnrolPanel course={course} onEnrol={enrol} pending={enrolling} progress={progress} />
          </div>
        </aside>
      </div>

      {related.length > 0 && (
        <section className={styles.related} aria-labelledby="related-title">
          <div className="container">
            <div className={styles.relatedHead}>
              <h2 id="related-title" className={styles.blockTitle}>More in {course.categoryInfo.name}</h2>
              <ButtonLink to={`/courses?category=${course.category}`} variant="secondary" size="sm" iconEnd={<ArrowRight aria-hidden="true" />}>
                View all
              </ButtonLink>
            </div>
            <CourseGrid courses={related} />
          </div>
        </section>
      )}

      {course.available && (
        <div className={`${styles.mobileBar} ${panelVisible ? '' : styles.mobileBarShown}`}>
          <EnrolPanel course={course} onEnrol={enrol} pending={enrolling} progress={progress} variant="bar" />
        </div>
      )}
      <EnrolDialog course={course} outcome={outcome} onClose={() => setOutcome(null)} />
    </article>
  );
}

function CourseNotFound() {
  useDocumentTitle('Course not found');
  return (
    <div className="container" style={{ paddingBlock: 'var(--sp-section)' }}>
      <EmptyState
        headingLevel="h1"
        icon={<BookX />}
        title="We couldn’t find that course"
        description={<p>It may have been renamed or the link may be incorrect. Browse the catalogue to find what you’re looking for.</p>}
        actions={<ButtonLink to="/courses">Explore all courses</ButtonLink>}
      />
    </div>
  );
}

function DetailSkeleton() {
  return (
    <div className="container" style={{ paddingBlock: 'var(--sp-12)', display: 'grid', gap: 'var(--sp-4)' }}>
      <LoadingAnnouncement label="Loading course" />
      <Skeleton width="30%" />
      <Skeleton width="60%" height="2.6rem" />
      <Skeleton width="80%" />
      <Skeleton width="45%" />
      <Skeleton height="280px" radius="var(--r-lg)" />
    </div>
  );
}
