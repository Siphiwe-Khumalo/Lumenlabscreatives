/** Lookups for catalogue courses that have lessons. */
import { allCourses, hasLessons } from '@/lib/catalog';
import type { CourseWithMeta } from '@/types/catalog';
import type { LearningCourse } from '@/types/learning';

export type PlayableCourse = LearningCourse & CourseWithMeta;


export const learningCourses: PlayableCourse[] = allCourses.filter((c): c is PlayableCourse => hasLessons(c));

const bySlug = new Map(learningCourses.map((c) => [c.slug, c]));

export function findLearningCourse(slug: string): PlayableCourse | undefined {
  return bySlug.get(slug);
}
