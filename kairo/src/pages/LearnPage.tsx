import { useEffect, useRef, useState } from 'react';
import { Link, Navigate, useParams } from 'react-router';
import { ArrowLeft, ArrowRight, Award, BookX, Check, CircleCheck, ListTree, X } from 'lucide-react';
import { CodeExercise } from '@/components/learning/CodeExercise';
import { CourseNavigation } from '@/components/learning/CourseNavigation';
import { LessonContent } from '@/components/learning/LessonContent';
import { Quiz } from '@/components/learning/Quiz';
import { Badge } from '@/components/ui/Badge';
import { Button, ButtonLink } from '@/components/ui/Button';
import { EmptyState } from '@/components/ui/EmptyState';
import { useStudent } from '@/hooks/useStudent';
import { useDocumentTitle } from '@/hooks/useDocumentTitle';
import { findLearningCourse, type PlayableCourse } from '@/lib/learning';
import { lessonTypeLabel } from '@/lib/format';
import { completionBlocker, courseProgress, isLessonComplete, lessonKey, lessonsOf } from '@/lib/progress';
import { studentStore } from '@/services/studentStore';
import type { LearningLesson } from '@/types/learning';
import styles from './LearnPage.module.css';

/** /learn/:courseSlug and /learn/:courseSlug/:lessonId */
export function LearnPage() {
  const { courseSlug = '', lessonId } = useParams();
  const student = useStudent();
  const course = findLearningCourse(courseSlug);

  if (!course) return <Message title="These lessons aren’t available" text="The course may still be in preparation, or the link may be incorrect." courseSlug={null} />;

  if (!student.enrolments[course.slug]) {
    return (
      <div className={styles.message}>
        <EmptyState
          headingLevel="h1"
          icon={<ListTree />}
          title={`Join ${course.title} to start learning`}
          description={<p>Joining adds the course to your demo learning. It is free and nothing is sent anywhere.</p>}
          actions={
            <>
              <Button onClick={() => studentStore.enrol(course.slug)}>Join this course</Button>
              <ButtonLink to={`/courses/${course.slug}`} variant="secondary">See course overview</ButtonLink>
            </>
          }
        />
      </div>
    );
  }

  if (!lessonId) return <Navigate to={`/learn/${course.slug}/${courseProgress(student, course).resumeLesson.id}`} replace />;

  const lesson = lessonsOf(course).find((l) => l.id === lessonId);
  if (!lesson) return <Message title="We couldn’t find that lesson" text="It may have been renamed or the link may be incorrect." courseSlug={course.slug} />;

  return <LessonView key={`${course.slug}/${lesson.id}`} course={course} lesson={lesson} />;
}

function Message({ title, text, courseSlug }: { title: string; text: string; courseSlug: string | null }) {
  useDocumentTitle(title);
  return (
    <div className={styles.message}>
      <EmptyState
        headingLevel="h1"
        icon={<BookX />}
        title={title}
        description={<p>{text}</p>}
        actions={courseSlug ? <ButtonLink to={`/learn/${courseSlug}`}>Go to the course</ButtonLink> : <ButtonLink to="/courses">Explore courses</ButtonLink>}
      />
    </div>
  );
}

function LessonView({ course, lesson }: { course: PlayableCourse; lesson: LearningLesson }) {
  useDocumentTitle(`${lesson.title} · ${course.title}`);
  const student = useStudent();
  const [drawerOpen, setDrawerOpen] = useState(false);

  useEffect(() => studentStore.openLesson(course.slug, lesson.id), [course.slug, lesson.id]);

  const lessons = lessonsOf(course);
  const index = lessons.indexOf(lesson);
  const previous = lessons[index - 1];
  const next = lessons[index + 1];
  const moduleIndex = course.curriculum.findIndex((m) => m.lessons.includes(lesson));
  const key = lessonKey(course.slug, lesson.id);
  const progress = courseProgress(student, course);
  const complete = isLessonComplete(student, course.slug, lesson.id);
  const blocker = completionBlocker(student, course.slug, lesson);
  const navigation = <CourseNavigation course={course} student={student} progress={progress} currentLessonId={lesson.id} onNavigate={() => setDrawerOpen(false)} />;

  return (
    <div className={`${styles.layout} tone-${course.categoryInfo.tone}`}>
      <aside className={styles.sidebar} aria-label="Course navigation">{navigation}</aside>

      <div className={styles.mobileBar}>
        <Button variant="secondary" size="sm" iconStart={<ListTree aria-hidden="true" />} onClick={() => setDrawerOpen(true)} aria-haspopup="dialog">
          Lessons
        </Button>
        <p><span className="visually-hidden">Course progress: </span>{progress.completedLessons} of {progress.totalLessons} done · <strong>{progress.percent}%</strong></p>
      </div>
      <LessonDrawer open={drawerOpen} onClose={() => setDrawerOpen(false)} title={course.title}>{navigation}</LessonDrawer>

      <article className={styles.article}>
        <header className={styles.head}>
          <p className={styles.module}>Module {moduleIndex + 1}: {course.curriculum[moduleIndex].title}</p>
          <h1 className={styles.title}>{lesson.title}</h1>
          <p className={styles.meta}>
            <span>Lesson {index + 1} of {lessons.length}</span>
            <span>{lessonTypeLabel[lesson.type]}</span>
            <span>{lesson.minutes} min</span>
            {complete && <Badge tone="brand" icon={<CircleCheck aria-hidden="true" />}>Completed</Badge>}
          </p>
        </header>

        <LessonContent blocks={lesson.blocks} />

        {lesson.exercise && (
          <CodeExercise
            exercise={lesson.exercise}
            record={student.exercises[key]}
            onCheck={(code, passed) => studentStore.recordExercise(course.slug, lesson.id, code, passed)}
            onSave={(code) => studentStore.saveExerciseCode(course.slug, lesson.id, code)}
          />
        )}
        {lesson.quiz && (
          <Quiz
            quiz={lesson.quiz}
            record={student.quizzes[key]}
            onComplete={(score, total) => studentStore.recordQuiz(course.slug, lesson.id, score, total)}
          />
        )}

        <div className={styles.completion} role="status">
          {complete ? (
            <p className={styles.completed}><CircleCheck aria-hidden="true" /> Lesson complete. The course is {progress.percent}% done.</p>
          ) : blocker ? (
            <p className={styles.blocker}>{blocker}</p>
          ) : (
            <Button iconStart={<Check aria-hidden="true" />} onClick={() => studentStore.completeLesson(course.slug, lesson.id)}>Mark lesson as complete</Button>
          )}
        </div>

        {progress.status === 'completed' && progress.certificate && (
          <section className={styles.finished} aria-labelledby="finished-title">
            <span className={styles.finishedIcon}><Award aria-hidden="true" /></span>
            <div>
              <h2 id="finished-title">You completed {course.title}</h2>
              <p>Every lesson is done, and your certificate of completion is ready.</p>
            </div>
            <ButtonLink to={`/certificates/${progress.certificate.reference}`}>View certificate</ButtonLink>
          </section>
        )}

        <nav className={styles.controls} aria-label="Lesson controls">
          {previous ? (
            <ButtonLink to={`/learn/${course.slug}/${previous.id}`} variant="secondary" iconStart={<ArrowLeft aria-hidden="true" />} aria-label={`Previous lesson: ${previous.title}`}>
              Previous
            </ButtonLink>
          ) : <span />}
          <Link to={`/courses/${course.slug}`} className={styles.overview}>Return to course overview</Link>
          {next ? (
            <ButtonLink to={`/learn/${course.slug}/${next.id}`} variant={complete ? 'primary' : 'secondary'} iconEnd={<ArrowRight aria-hidden="true" />} aria-label={`Next lesson: ${next.title}`}>
              Next
            </ButtonLink>
          ) : <span />}
        </nav>
      </article>
    </div>
  );
}

/** Course navigation on phones and tablets. */
function LessonDrawer({ open, onClose, title, children }: { open: boolean; onClose: () => void; title: string; children: React.ReactNode }) {
  const ref = useRef<HTMLDialogElement>(null);

  useEffect(() => {
    const dialog = ref.current;
    if (!dialog) return;
    if (open && !dialog.open) {
      dialog.showModal();
      document.body.classList.add('is-locked');
    } else if (!open && dialog.open) {
      dialog.close();
    }
    return () => document.body.classList.remove('is-locked');
  }, [open]);

  return (
    <dialog ref={ref} className={styles.drawer} aria-label={`Lessons in ${title}`} onClose={onClose} onClick={(event) => event.target === ref.current && onClose()}>
      <div className={styles.drawerInner}>
        <button type="button" className={styles.drawerClose} onClick={onClose} aria-label="Close lessons"><X aria-hidden="true" /></button>
        {children}
      </div>
    </dialog>
  );
}
