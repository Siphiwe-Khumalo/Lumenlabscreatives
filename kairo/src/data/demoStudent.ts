/**
 * DEMO STUDENT (fictional). Creates the starting state for the demo learning
 * environment. Only events are seeded (lessons completed, quizzes answered);
 * every figure shown in the UI is calculated from them.
 */
import { findLearningCourse } from '@/lib/learning';
import { lessonKey, lessonsOf } from '@/lib/progress';
import type { StudentState } from '@/types/learning';

const MINUTE = 60_000;
const HOUR = 60 * MINUTE;
const DAY = 24 * HOUR;

export function createNewStudent(now = Date.now()): StudentState {
  return {
    version: 1,
    profile: { name: 'Demo Student', goal: 'Find a first course', joinedAt: new Date(now).toISOString() },
    enrolments: {},
    lessons: {},
    quizzes: {},
    exercises: {},
    certificates: [],
  };
}

/** Which lessons the sample student has finished, as days before today (in lesson order). */
const sampleHistory: { course: string; daysAgo: number[]; nextOpened: boolean }[] = [
  { course: 'introduction-to-programming', daysAgo: [12, 12, 11, 9, 8], nextOpened: false },
  { course: 'introduction-to-cybersecurity', daysAgo: [6, 5], nextOpened: true },
  { course: 'html-fundamentals', daysAgo: [3, 3, 1], nextOpened: true },
];

export function createSampleStudent(createReference: () => string, now = Date.now()): StudentState {
  const state = createNewStudent(now);
  const at = (daysAgo: number, offset = 0) => new Date(now - daysAgo * DAY - HOUR + offset).toISOString();
  state.profile = { name: 'Naledi Dlamini', goal: 'Become a web developer', joinedAt: at(14) };

  for (const { course: slug, daysAgo, nextOpened } of sampleHistory) {
    const course = findLearningCourse(slug);
    if (!course) continue;
    const lessons = lessonsOf(course);
    const lastDay = daysAgo[daysAgo.length - 1];
    const finishedAt = at(lastDay, 30 * MINUTE);

    daysAgo.forEach((day, index) => {
      const lesson = lessons[index];
      if (!lesson) return;
      const when = at(day, index * MINUTE);
      const key = lessonKey(slug, lesson.id);
      state.lessons[key] = { openedAt: when, completedAt: when };
      if (lesson.quiz) {
        const total = lesson.quiz.questions.length;
        const score = total - 1; // one wrong answer, still a pass
        state.quizzes[key] = { attempts: 1, bestScore: score, lastScore: score, total, passedAt: when };
      }
      if (lesson.exercise) {
        state.exercises[key] = { attempts: 2, passedAt: when, code: lesson.exercise.files.map((f) => f.solution) };
      }
    });

    const opened = nextOpened ? lessons[daysAgo.length] : undefined;
    const last = opened ?? lessons[Math.min(daysAgo.length, lessons.length) - 1];
    if (opened) state.lessons[lessonKey(slug, opened.id)] = { openedAt: finishedAt };
    state.enrolments[slug] = { enrolledAt: at(daysAgo[0], -HOUR), lastLessonId: last.id, lastOpenedAt: finishedAt };

    if (lessons.every((l) => state.lessons[lessonKey(slug, l.id)]?.completedAt)) {
      state.certificates.push({
        reference: createReference(),
        courseSlug: slug,
        courseTitle: course.title,
        studentName: state.profile.name,
        issuedAt: finishedAt,
      });
    }
  }
  return state;
}
