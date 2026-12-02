/**
 * Catalogue service: the ONLY place pages get course data from.
 *
 * For now it resolves from local mock data with a short simulated network delay,
 * so loading states are exercised exactly as they will be with a real API.
 * Phase 3: replace each function body with a fetch() to the backend; the
 * signatures and return types should not need to change.
 */
import { allCourses, allPaths, countByCategory, findCourse, type PathWithCourses } from '@/lib/catalog';
import { categories } from '@/data/categories';
import type { Category, CategoryId, CourseWithMeta } from '@/types/catalog';

const SIMULATED_LATENCY_MS = 350;

function respond<T>(value: T): Promise<T> {
  return new Promise((resolve) => setTimeout(() => resolve(value), SIMULATED_LATENCY_MS));
}

export const catalogService = {
  listCourses(): Promise<CourseWithMeta[]> {
    return respond(allCourses);
  },
  listFeaturedCourses(): Promise<CourseWithMeta[]> {
    return respond(allCourses.filter((c) => c.featured && c.available));
  },
  /** Resolves to null when the slug does not exist (the UI shows a not-found state). */
  getCourse(slug: string): Promise<CourseWithMeta | null> {
    return respond(findCourse(slug) ?? null);
  },
  listCategories(): Promise<(Category & { courseCount: number })[]> {
    const counts: Record<CategoryId, number> = countByCategory();
    return respond(categories.map((c) => ({ ...c, courseCount: counts[c.id] })));
  },
  listPaths(): Promise<PathWithCourses[]> {
    return respond(allPaths);
  },
};
