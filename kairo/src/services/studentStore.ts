/**
 * Student store: the demo session and every action that changes progress.
 * Components read it with the hooks in src/hooks/useStudent.ts and never
 * write to storage themselves. Rules live in src/lib/progress.ts.
 */
import { createNewStudent, createSampleStudent } from '@/data/demoStudent';
import { findLearningCourse } from '@/lib/learning';
import { completionBlocker, courseProgress, isPass, lessonKey, lessonsOf } from '@/lib/progress';
import { localStudentRepository, type StoredSession, type StudentRepository } from './studentRepository';
import type { LearningLesson, StudentState } from '@/types/learning';

export interface StudentSnapshot extends StoredSession {
  /** False when the browser refuses to store data (private mode, quota). */
  saved: boolean;
}

function createReference(): string {
  // No 0/O or 1/I, so references are easy to read aloud and retype.
  const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  const bytes = crypto.getRandomValues(new Uint8Array(8));
  const code = Array.from(bytes, (b) => alphabet[b % alphabet.length]).join('');
  return `KAIRO-${new Date().getFullYear()}-${code.slice(0, 4)}-${code.slice(4)}`;
}

function findLesson(courseSlug: string, lessonId: string): LearningLesson | undefined {
  const course = findLearningCourse(courseSlug);
  return course && lessonsOf(course).find((l) => l.id === lessonId);
}

/** Completes a lesson and issues the course certificate when it was the last one. */
function withLessonCompleted(state: StudentState, courseSlug: string, lesson: LearningLesson): StudentState {
  const course = findLearningCourse(courseSlug);
  const key = lessonKey(courseSlug, lesson.id);
  if (!course || !state.enrolments[courseSlug] || state.lessons[key]?.completedAt) return state;
  if (completionBlocker(state, courseSlug, lesson)) return state;

  const now = new Date().toISOString();
  const next: StudentState = {
    ...state,
    lessons: { ...state.lessons, [key]: { openedAt: state.lessons[key]?.openedAt ?? now, completedAt: now } },
  };
  const { status, certificate } = courseProgress(next, course);
  if (status !== 'completed' || certificate) return next;
  return {
    ...next,
    certificates: [
      ...next.certificates,
      { reference: createReference(), courseSlug, courseTitle: course.title, studentName: next.profile.name, issuedAt: now },
    ],
  };
}

function createStudentStore(repository: StudentRepository) {
  let snapshot: StudentSnapshot = { ...repository.load(), saved: true };
  const listeners = new Set<() => void>();
  const emit = () => listeners.forEach((listener) => listener());

  repository.onExternalChange(() => {
    snapshot = { ...repository.load(), saved: true };
    emit();
  });

  function commit(session: StoredSession) {
    snapshot = { ...session, saved: repository.save(session) };
    emit();
  }

  /** Applies a change to the active student; ignored when no demo is open. */
  function update(change: (state: StudentState) => StudentState) {
    if (!snapshot.active || !snapshot.student) return;
    const next = change(snapshot.student);
    if (next !== snapshot.student) commit({ active: true, student: next });
  }

  return {
    subscribe(listener: () => void) {
      listeners.add(listener);
      return () => {
        listeners.delete(listener);
      };
    },
    getSnapshot: () => snapshot,

    /* ---- Demo session ---- */
    startSample: () => commit({ active: true, student: createSampleStudent(createReference) }),
    startFresh: () => commit({ active: true, student: createNewStudent() }),
    resume: () => commit({ active: snapshot.student !== null, student: snapshot.student }),
    exit: () => commit({ active: false, student: snapshot.student }),
    reset: () => commit({ active: false, student: null }),
    rename: (name: string) => update((s) => ({ ...s, profile: { ...s.profile, name } })),

    /* ---- Learning ---- */
    enrol(courseSlug: string) {
      if (!findLearningCourse(courseSlug)) return;
      update((s) =>
        s.enrolments[courseSlug]
          ? s
          : { ...s, enrolments: { ...s.enrolments, [courseSlug]: { enrolledAt: new Date().toISOString() } } },
      );
    },
    openLesson(courseSlug: string, lessonId: string) {
      update((s) => {
        const enrolment = s.enrolments[courseSlug];
        if (!enrolment || !findLesson(courseSlug, lessonId)) return s;
        const now = new Date().toISOString();
        const key = lessonKey(courseSlug, lessonId);
        return {
          ...s,
          enrolments: { ...s.enrolments, [courseSlug]: { ...enrolment, lastLessonId: lessonId, lastOpenedAt: now } },
          lessons: { ...s.lessons, [key]: { ...s.lessons[key], openedAt: now } },
        };
      });
    },
    completeLesson(courseSlug: string, lessonId: string) {
      const lesson = findLesson(courseSlug, lessonId);
      if (lesson) update((s) => withLessonCompleted(s, courseSlug, lesson));
    },
    recordQuiz(courseSlug: string, lessonId: string, score: number, total: number) {
      const lesson = findLesson(courseSlug, lessonId);
      if (!lesson) return;
      update((s) => {
        const key = lessonKey(courseSlug, lessonId);
        const previous = s.quizzes[key];
        const record = {
          attempts: (previous?.attempts ?? 0) + 1,
          bestScore: Math.max(previous?.bestScore ?? 0, score),
          lastScore: score,
          total,
          passedAt: previous?.passedAt ?? (isPass(score, total) ? new Date().toISOString() : undefined),
        };
        return withLessonCompleted({ ...s, quizzes: { ...s.quizzes, [key]: record } }, courseSlug, lesson);
      });
    },
    recordExercise(courseSlug: string, lessonId: string, code: string[], passed: boolean) {
      const lesson = findLesson(courseSlug, lessonId);
      if (!lesson) return;
      update((s) => {
        const key = lessonKey(courseSlug, lessonId);
        const previous = s.exercises[key];
        const record = {
          attempts: (previous?.attempts ?? 0) + 1,
          passedAt: previous?.passedAt ?? (passed ? new Date().toISOString() : undefined),
          code,
        };
        return withLessonCompleted({ ...s, exercises: { ...s.exercises, [key]: record } }, courseSlug, lesson);
      });
    },
    /** Saves work in progress without counting an attempt; undefined clears it. */
    saveExerciseCode(courseSlug: string, lessonId: string, code: string[] | undefined) {
      update((s) => {
        const key = lessonKey(courseSlug, lessonId);
        return { ...s, exercises: { ...s.exercises, [key]: { ...(s.exercises[key] ?? { attempts: 0 }), code } } };
      });
    },
  };
}

export const studentStore = createStudentStore(localStudentRepository);
