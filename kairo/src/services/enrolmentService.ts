/**
 * Enrolment and purchase seam.
 *
 * Phase 2: courses with lessons can be joined inside the demo learning
 * environment, where enrolment is stored in this browser only. There are still
 * no accounts or payments: other requests resolve to `unavailable`, and
 * nothing is charged. Phase 3 (accounts, payments) replaces these bodies.
 */
import { studentStore } from './studentStore';
import type { CourseWithMeta } from '@/types/catalog';

export type EnrolmentOutcome =
  | { status: 'unavailable'; reason: 'payments-not-live' | 'lessons-not-ready' }
  | { status: 'demo-available'; courseSlug: string }
  | { status: 'enrolled'; courseSlug: string }
  | { status: 'checkout'; checkoutUrl: string };

export const enrolmentService = {
  async requestEnrolment(course: CourseWithMeta): Promise<EnrolmentOutcome> {
    if (!course.available) return { status: 'unavailable', reason: 'lessons-not-ready' };
    if (course.access === 'premium') return { status: 'unavailable', reason: 'payments-not-live' };
    if (!studentStore.getSnapshot().active) return { status: 'demo-available', courseSlug: course.slug };
    studentStore.enrol(course.slug);
    return { status: 'enrolled', courseSlug: course.slug };
  },
};
