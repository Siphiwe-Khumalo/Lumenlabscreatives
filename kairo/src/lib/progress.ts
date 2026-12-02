/**
 * Progress rules: pure functions from (course content, student state) to what
 * the UI shows. Nothing here touches storage or React, and no percentage is
 * ever stored: every screen calculates it here, so they always agree.
 */
import type { PathWithCourses } from '@/lib/catalog';
import { findLearningCourse, type PlayableCourse } from '@/lib/learning';
import type { CertificateRecord, LearningCourse, LearningLesson, StudentState } from '@/types/learning';

export const QUIZ_PASS_RATIO = 0.7;

export type ProgressStatus = 'not-started' | 'in-progress' | 'completed';

export const lessonKey = (courseSlug: string, lessonId: string) => `${courseSlug}/${lessonId}`;

export function lessonsOf(course: LearningCourse): LearningLesson[] {
  return course.curriculum.flatMap((mod) => mod.lessons);
}

/** Floors, so 100% only ever appears when everything is done. */
export function percent(done: number, total: number): number {
  return total === 0 ? 0 : Math.floor((done / total) * 100);
}

function statusOf(done: number, total: number, started: boolean): ProgressStatus {
  if (total > 0 && done === total) return 'completed';
  return started || done > 0 ? 'in-progress' : 'not-started';
}

export function isLessonComplete(state: StudentState, courseSlug: string, lessonId: string): boolean {
  return Boolean(state.lessons[lessonKey(courseSlug, lessonId)]?.completedAt);
}

export interface CourseProgress {
  enrolled: boolean;
  status: ProgressStatus;
  completedLessons: number;
  totalLessons: number;
  remainingLessons: number;
  percent: number;
  quizzesPassed: number;
  totalQuizzes: number;
  /** Where "Continue" should go: last opened unfinished lesson, else the next unfinished one. */
  resumeLesson: LearningLesson;
  certificate?: CertificateRecord;
}

export function courseProgress(state: StudentState, course: LearningCourse): CourseProgress {
  const lessons = lessonsOf(course);
  const enrolment = state.enrolments[course.slug];
  const isDone = (l: LearningLesson) => isLessonComplete(state, course.slug, l.id);
  const done = lessons.filter(isDone).length;
  const quizzes = lessons.filter((l) => l.quiz);
  const opened = lessons.some((l) => state.lessons[lessonKey(course.slug, l.id)]);

  const last = lessons.find((l) => l.id === enrolment?.lastLessonId);
  const resumeLesson = last && !isDone(last) ? last : (nextUnfinished(lessons, isDone, last) ?? lessons[0]);

  return {
    enrolled: Boolean(enrolment),
    status: statusOf(done, lessons.length, opened),
    completedLessons: done,
    totalLessons: lessons.length,
    remainingLessons: lessons.length - done,
    percent: percent(done, lessons.length),
    quizzesPassed: quizzes.filter((l) => state.quizzes[lessonKey(course.slug, l.id)]?.passedAt).length,
    totalQuizzes: quizzes.length,
    resumeLesson,
    certificate: state.certificates.find((c) => c.courseSlug === course.slug),
  };
}

/** First unfinished lesson after `from`, wrapping round to earlier skipped lessons. */
function nextUnfinished(lessons: LearningLesson[], isDone: (l: LearningLesson) => boolean, from?: LearningLesson) {
  const start = from ? lessons.indexOf(from) + 1 : 0;
  return [...lessons.slice(start), ...lessons.slice(0, start)].find((l) => !isDone(l));
}

export interface PathProgress {
  status: ProgressStatus;
  percent: number;
  completedLessons: number;
  totalLessons: number;
  completedCourses: number;
  totalCourses: number;
  /** First course in order that is not finished; undefined once the path is complete. */
  nextCourse?: LearningCourse;
}

export function pathProgress(state: StudentState, path: PathWithCourses): PathProgress {
  const courses = path.courseList.flatMap((c) => findLearningCourse(c.slug) ?? []);
  const all = courses.map((c) => courseProgress(state, c));
  const completedLessons = all.reduce((n, p) => n + p.completedLessons, 0);
  const totalLessons = all.reduce((n, p) => n + p.totalLessons, 0);
  return {
    status: statusOf(completedLessons, totalLessons, all.some((p) => p.enrolled)),
    percent: percent(completedLessons, totalLessons),
    completedLessons,
    totalLessons,
    completedCourses: all.filter((p) => p.status === 'completed').length,
    totalCourses: path.courseList.length,
    nextCourse: courses.find((_, i) => all[i].status !== 'completed'),
  };
}

export interface EnrolledCourse {
  course: PlayableCourse;
  progress: CourseProgress;
}

/** Enrolled courses, most recently opened first. */
export function enrolledCourses(state: StudentState): EnrolledCourse[] {
  const touched = (slug: string) => state.enrolments[slug].lastOpenedAt ?? state.enrolments[slug].enrolledAt;
  return Object.keys(state.enrolments)
    .flatMap((slug) => findLearningCourse(slug) ?? [])
    .map((course) => ({ course, progress: courseProgress(state, course) }))
    .sort((a, b) => touched(b.course.slug).localeCompare(touched(a.course.slug)));
}

export interface OverallProgress {
  percent: number;
  completedLessons: number;
  totalLessons: number;
  remainingLessons: number;
  completedCourses: number;
  quizzesPassed: number;
  certificates: number;
}

/** Across every enrolled course. */
export function overallProgress(state: StudentState): OverallProgress {
  const all = enrolledCourses(state).map((e) => e.progress);
  const completedLessons = all.reduce((n, p) => n + p.completedLessons, 0);
  const totalLessons = all.reduce((n, p) => n + p.totalLessons, 0);
  return {
    percent: percent(completedLessons, totalLessons),
    completedLessons,
    totalLessons,
    remainingLessons: totalLessons - completedLessons,
    completedCourses: all.filter((p) => p.status === 'completed').length,
    quizzesPassed: all.reduce((n, p) => n + p.quizzesPassed, 0),
    certificates: state.certificates.length,
  };
}

export interface RecentLesson {
  course: PlayableCourse;
  lesson: LearningLesson;
  openedAt: string;
  completed: boolean;
}

export function recentLessons(state: StudentState, limit: number): RecentLesson[] {
  return Object.entries(state.lessons)
    .sort(([, a], [, b]) => b.openedAt.localeCompare(a.openedAt))
    .flatMap(([key, record]) => {
      const [slug, lessonId] = key.split('/');
      const course = findLearningCourse(slug);
      const lesson = course && lessonsOf(course).find((l) => l.id === lessonId);
      return course && lesson ? [{ course, lesson, openedAt: record.openedAt, completed: Boolean(record.completedAt) }] : [];
    })
    .slice(0, limit);
}

export interface ActivityDay {
  date: Date;
  lessons: number;
}

/** Lessons completed per local calendar day, oldest first, ending today. */
export function activityByDay(state: StudentState, days: number, now = new Date()): ActivityDay[] {
  const counts = new Map<string, number>();
  for (const { completedAt } of Object.values(state.lessons)) {
    if (!completedAt) continue;
    const key = new Date(completedAt).toDateString();
    counts.set(key, (counts.get(key) ?? 0) + 1);
  }
  return Array.from({ length: days }, (_, i) => {
    const date = new Date(now.getFullYear(), now.getMonth(), now.getDate() - (days - 1 - i));
    return { date, lessons: counts.get(date.toDateString()) ?? 0 };
  });
}

export const isPass = (score: number, total: number) => total > 0 && score / total >= QUIZ_PASS_RATIO;

/** What still has to happen before a lesson may be marked complete, or null when nothing does. */
export function completionBlocker(state: StudentState, courseSlug: string, lesson: LearningLesson): string | null {
  const key = lessonKey(courseSlug, lesson.id);
  if (lesson.quiz && !state.quizzes[key]?.passedAt) {
    return `Score ${Math.round(QUIZ_PASS_RATIO * 100)}% or more in the quiz to complete this lesson.`;
  }
  if (lesson.exercise && !state.exercises[key]?.passedAt) return 'Meet every exercise requirement to complete this lesson.';
  return null;
}
