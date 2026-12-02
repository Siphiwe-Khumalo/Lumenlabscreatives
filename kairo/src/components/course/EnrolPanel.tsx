import { Link } from 'react-router';
import { Check, Info, Sparkles } from 'lucide-react';
import { Button, ButtonLink } from '@/components/ui/Button';
import { AccessBadge, CourseBadge } from '@/components/ui/Badge';
import { Dialog } from '@/components/ui/Dialog';
import { ProgressBar } from '@/components/ui/ProgressBar';
import type { EnrolmentOutcome } from '@/services/enrolmentService';
import { formatDuration, pluralise } from '@/lib/format';
import type { CourseProgress } from '@/lib/progress';
import type { CourseWithMeta } from '@/types/catalog';
import styles from './EnrolPanel.module.css';

interface EnrolPanelProps {
  course: CourseWithMeta;
  onEnrol: () => void;
  pending?: boolean;
  variant?: 'panel' | 'bar';
  /** Present once the demo student has joined this course. */
  progress?: CourseProgress;
}

/**
 * Enrolment call to action. Structured for both access models: free courses
 * enrol directly; premium courses will route to checkout once payments exist.
 * The page owns the enrolment request and its single result dialog.
 */
export function EnrolPanel({ course, onEnrol, pending = false, variant = 'panel', progress }: EnrolPanelProps) {
  const isPremium = course.access === 'premium';
  const lessons = course.curriculum.flatMap((m) => m.lessons);
  const practical = lessons.filter((l) => l.type === 'exercise' || l.type === 'project').length;
  const ctaLabel = isPremium ? 'Get Premium access' : 'Enrol for free';
  const learnLabel =
    progress?.status === 'completed' ? 'Review course' : progress?.status === 'in-progress' ? 'Continue learning' : 'Start learning';

  if (!course.available) {
    return (
      <div className={styles.panel}>
        <div className={styles.head}>
          <CourseBadge course={course} />
          <p className={styles.price}>Lessons in preparation</p>
          <p className={styles.priceNote}>You can preview the planned curriculum. Enrolment opens when the lessons are ready.</p>
        </div>
        <ButtonLink block size="lg" to="/courses">See courses to start now</ButtonLink>
        <a href="#curriculum" className={styles.secondaryLink}>Preview the curriculum</a>
        <ul className={styles.includes} aria-label="Planned for this course">
          <li><Check aria-hidden="true" /> {pluralise(lessons.length, 'lesson')} planned · {formatDuration(course.totalMinutes)}</li>
          <li><Check aria-hidden="true" /> Planned as a {isPremium ? 'Premium' : 'free'} course</li>
        </ul>
      </div>
    );
  }

  if (variant === 'bar') {
    return (
      <div className={styles.bar}>
        <div className={styles.barText}>
          <AccessBadge access={course.access} />
          <span>{progress ? `${progress.percent}% complete` : formatDuration(course.totalMinutes)}</span>
        </div>
        {progress ? (
          <ButtonLink to={`/learn/${course.slug}`}>{learnLabel}</ButtonLink>
        ) : (
          <Button onClick={onEnrol} disabled={pending}>{ctaLabel}</Button>
        )}
      </div>
    );
  }

  return (
    <div className={`${styles.panel} ${isPremium ? styles.premium : ''}`}>
      <div className={styles.head}>
        <AccessBadge access={course.access} />
        <p className={styles.price}>
          {isPremium ? (
            <>
              <Sparkles aria-hidden="true" /> Included with KAIRO Premium
            </>
          ) : (
            'Free to learn'
          )}
        </p>
        {isPremium && <p className={styles.priceNote}>Pricing will be announced when Premium launches.</p>}
      </div>

      {progress ? (
        <>
          <ProgressBar
            percent={progress.percent}
            label="Your course progress"
            detail={`${progress.completedLessons} of ${pluralise(progress.totalLessons, 'lesson')}`}
          />
          <ButtonLink block size="lg" to={`/learn/${course.slug}`}>{learnLabel}</ButtonLink>
          {progress.certificate && (
            <ButtonLink block variant="secondary" to={`/certificates/${progress.certificate.reference}`}>View certificate</ButtonLink>
          )}
        </>
      ) : (
        <Button block size="lg" onClick={onEnrol} disabled={pending}>{ctaLabel}</Button>
      )}
      <a href="#curriculum" className={styles.secondaryLink}>Preview the curriculum</a>

      <ul className={styles.includes} aria-label="This course includes">
        <li><Check aria-hidden="true" /> {pluralise(lessons.length, 'lesson')} · {formatDuration(course.totalMinutes)}</li>
        <li><Check aria-hidden="true" /> {pluralise(practical, 'hands-on exercise or project', 'hands-on exercises and projects')}</li>
        <li><Check aria-hidden="true" /> Learn at your own pace</li>
        {isPremium && <li><Check aria-hidden="true" /> All Premium courses in the catalogue</li>}
      </ul>

      {isPremium && (
        <p className={styles.alt}>
          New to the topic? <Link to={`/courses?category=${course.category}&access=free`}>Start with a free {course.categoryInfo.shortName.toLowerCase()} course</Link>.
        </p>
      )}
    </div>
  );
}

/** Explains why a visitor can't join yet, or offers the demo when the course has lessons. */
export function EnrolDialog({ course, outcome, onClose }: { course: CourseWithMeta; outcome: EnrolmentOutcome | null; onClose: () => void }) {
  const isPremium = course.access === 'premium';

  if (outcome?.status === 'demo-available') {
    return (
      <Dialog
        open
        onClose={onClose}
        title="Try this course in the demo"
        footer={
          <>
            <Button variant="secondary" onClick={onClose}>Not now</Button>
            <ButtonLink to={`/demo?next=${encodeURIComponent(`/courses/${course.slug}`)}`}>Enter the demo</ButtonLink>
          </>
        }
      >
        <p>
          KAIRO accounts aren’t live yet, but <strong>{course.title}</strong> is ready to try in the demo learning
          environment, with lessons, exercises and quizzes.
        </p>
        <p className={styles.dialogNote}>
          <Info aria-hidden="true" /> No registration is needed. Demo progress is saved only in this browser.
        </p>
      </Dialog>
    );
  }

  return (
    <Dialog
      open={outcome !== null}
      onClose={onClose}
      title={isPremium ? 'Premium access isn’t on sale yet' : 'Lessons are on the way'}
      footer={
        <>
          <Button variant="secondary" onClick={onClose}>Keep exploring this course</Button>
          <ButtonLink to={isPremium ? '/courses?access=free' : '/courses'} onClick={onClose}>
            {isPremium ? 'Browse free courses' : 'Explore more courses'}
          </ButtonLink>
        </>
      }
    >
      {isPremium ? (
        <p>
          <strong>{course.title}</strong> will be part of KAIRO Premium. Premium purchases are not available in this
          preview, so no payment has been taken and no details have been stored.
        </p>
      ) : (
        <p>
          The lessons for <strong>{course.title}</strong> aren’t ready yet. You can explore its planned curriculum on this
          page, or choose a course that is ready to start.
        </p>
      )}
      <p className={styles.dialogNote}>
        <Info aria-hidden="true" /> This is a preview of the KAIRO platform. Student accounts are not available yet.
      </p>
    </Dialog>
  );
}
