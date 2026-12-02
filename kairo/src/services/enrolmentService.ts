/**
 * Enrolment and purchase seam.
 *
 * Phase 1 has no accounts, payments or persistence, so every request
 * resolves to `unavailable`. Nothing is stored and nothing is charged.
 * Phase 2 (accounts) and Phase 3 (payments) replace these bodies; the UI
 * already handles the `enrolled` and `checkout` outcomes' shapes.
 */
import type { CourseWithMeta } from '@/types/catalog';

export type EnrolmentOutcome =
  | { status: 'unavailable'; reason: 'accounts-not-live' | 'payments-not-live' }
  | { status: 'enrolled'; courseSlug: string }
  | { status: 'checkout'; checkoutUrl: string };

export const enrolmentService = {
  async requestEnrolment(course: CourseWithMeta): Promise<EnrolmentOutcome> {
    return course.access === 'premium'
      ? { status: 'unavailable', reason: 'payments-not-live' }
      : { status: 'unavailable', reason: 'accounts-not-live' };
  },
};
