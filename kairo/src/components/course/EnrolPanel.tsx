import { Link } from 'react-router';
import { Check, Info, Sparkles } from 'lucide-react';
import { Button, ButtonLink } from '@/components/ui/Button';
import { AccessBadge } from '@/components/ui/Badge';
import { Dialog } from '@/components/ui/Dialog';
import type { EnrolmentOutcome } from '@/services/enrolmentService';
import { formatDuration, pluralise } from '@/lib/format';
import type { CourseWithMeta } from '@/types/catalog';
import styles from './EnrolPanel.module.css';

interface EnrolPanelProps {
  course: CourseWithMeta;
  onEnrol: () => void;
  pending?: boolean;
  variant?: 'panel' | 'bar';
}

/**
 * Enrolment call to action. Structured for both access models: free courses
 * enrol directly; premium courses will route to checkout once payments exist.
 * The page owns the enrolment request and its single result dialog.
 */
export function EnrolPanel({ course, onEnrol, pending = false, variant = 'panel' }: EnrolPanelProps) {
  const isPremium = course.access === 'premium';
  const lessons = course.curriculum.flatMap((m) => m.lessons);
  const practical = lessons.filter((l) => l.type === 'exercise' || l.type === 'project').length;
  const ctaLabel = isPremium ? 'Get Premium access' : 'Enrol for free';

  if (variant === 'bar') {
    return (
      <div className={styles.bar}>
        <div className={styles.barText}>
          <AccessBadge access={course.access} />
          <span>{formatDuration(course.totalMinutes)}</span>
        </div>
        <Button onClick={onEnrol} disabled={pending}>{ctaLabel}</Button>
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

      <Button block size="lg" onClick={onEnrol} disabled={pending}>{ctaLabel}</Button>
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

/** Result of an enrolment request. In Phase 1 this always explains that enrolment/purchase isn't live. */
export function EnrolDialog({ course, outcome, onClose }: { course: CourseWithMeta; outcome: EnrolmentOutcome | null; onClose: () => void }) {
  const isPremium = course.access === 'premium';
  return (
    <Dialog
      open={outcome !== null}
      onClose={onClose}
      title={isPremium ? 'Premium access isn’t on sale yet' : 'Enrolment opens soon'}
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
          KAIRO accounts aren’t live yet, so we can’t save your enrolment in <strong>{course.title}</strong>. Nothing has
          been stored. You can still explore the full curriculum on this page.
        </p>
      )}
      <p className={styles.dialogNote}>
        <Info aria-hidden="true" /> This is a preview of the KAIRO platform. Accounts and enrolment are coming in the next release.
      </p>
    </Dialog>
  );
}
