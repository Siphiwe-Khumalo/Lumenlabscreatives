/**
 * Synchronous helpers over the mock catalogue: enrichment and lookups.
 * Pages should go through src/services/catalogService.ts instead of calling
 * these directly, so the data source can change without touching the UI.
 */
import { categories, getCategory } from '@/data/categories';
import { courses } from '@/data/courses';
import { getInstructor } from '@/data/instructors';
import { learningPaths } from '@/data/paths';
import type { CategoryId, Course, CourseWithMeta, LearningPath } from '@/types/catalog';
import type { LearningCourse } from '@/types/learning';

export function hasLessons(course: Course): course is LearningCourse {
  return course.curriculum.every((mod) => mod.lessons.every((lesson) => 'blocks' in lesson));
}

export function withMeta(course: Course): CourseWithMeta {
  const lessons = course.curriculum.flatMap((mod) => mod.lessons);
  return {
    ...course,
    totalMinutes: lessons.reduce((sum, lesson) => sum + lesson.minutes, 0),
    lessonCount: lessons.length,
    categoryInfo: getCategory(course.category),
    instructor: getInstructor(course.instructorId),
    available: hasLessons(course),
  };
}

export const allCourses: CourseWithMeta[] = courses.map(withMeta);
const bySlug = new Map(allCourses.map((c) => [c.slug, c]));

export function findCourse(slug: string): CourseWithMeta | undefined {
  return bySlug.get(slug);
}

/** Courses that can be started now, per learning area. */
export function countByCategory(): Record<CategoryId, number> {
  const counts = Object.fromEntries(categories.map((c) => [c.id, 0])) as Record<CategoryId, number>;
  for (const course of allCourses) if (course.available) counts[course.category] += 1;
  return counts;
}

export interface PathWithCourses extends LearningPath {
  courseList: CourseWithMeta[];
  totalMinutes: number;
  /** Skills from every course in the path, without repeats. */
  skills: string[];
}

export function expandPath(path: LearningPath): PathWithCourses {
  const courseList = path.courses.map((slug) => {
    const course = bySlug.get(slug);
    if (!course) throw new Error(`Path ${path.slug} references unknown course ${slug}`);
    return course;
  });
  return {
    ...path,
    courseList,
    totalMinutes: courseList.reduce((s, c) => s + c.totalMinutes, 0),
    skills: [...new Set(courseList.flatMap((c) => c.skills))],
  };
}

export const allPaths: PathWithCourses[] = learningPaths.map(expandPath);

export function pathsContaining(slug: string): PathWithCourses[] {
  return allPaths.filter((p) => p.courses.includes(slug));
}
