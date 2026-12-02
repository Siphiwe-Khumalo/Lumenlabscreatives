import type { Course, CurriculumModule, Lesson } from './catalog';

/* ==========================================================================
   Lesson content. Content is plain data, so it can come from an API or CMS
   later without touching the components that render it.
   ========================================================================== */

export type CodeLanguage = 'html' | 'css' | 'javascript' | 'text';

/** Text fields support two inline marks only: `code` and **strong**. */
export type LessonBlock =
  | { kind: 'heading'; text: string }
  | { kind: 'text'; text: string }
  | { kind: 'list'; items: string[]; ordered?: boolean }
  | { kind: 'code'; language: CodeLanguage; code: string; caption?: string }
  | { kind: 'note'; title: string; text: string }
  | { kind: 'table'; caption: string; head: string[]; rows: string[][] }
  | { kind: 'diagram'; diagram: Diagram; caption: string }
  | { kind: 'takeaways'; items: string[] }
  | { kind: 'task'; title: string; steps: string[] }
  | { kind: 'check'; question: QuizQuestion };

export type Diagram =
  | { type: 'flow'; steps: { title: string; text?: string }[] }
  | { type: 'layers'; layers: { title: string; text?: string }[] }
  | { type: 'box-model' };

/* ---- Quizzes ------------------------------------------------------------- */

interface QuestionBase {
  id: string;
  prompt: string;
  /** Shown after answering, whether right or wrong. */
  explanation: string;
}
export interface MultipleChoiceQuestion extends QuestionBase {
  type: 'multiple-choice';
  options: string[];
  /** Index into `options`. */
  answer: number;
}
export interface TrueFalseQuestion extends QuestionBase {
  type: 'true-false';
  answer: boolean;
}
export type QuizQuestion = MultipleChoiceQuestion | TrueFalseQuestion;

export interface QuizDefinition {
  questions: QuizQuestion[];
}

/* ---- Coding exercises ----------------------------------------------------- */

export type ExerciseLanguage = 'html' | 'css' | 'javascript';

export interface ExerciseFile {
  language: ExerciseLanguage;
  name: string;
  starter: string;
  solution: string;
  readOnly?: boolean;
}

export interface ExerciseRequirement {
  label: string;
  /**
   * JavaScript expression that must be truthy.
   * - HTML/CSS: runs in the preview frame with helpers `$`, `$$`, `css(sel, prop)`.
   * - JavaScript: runs in the student's scope, plus `logs` (console output lines).
   */
  test: string;
}

export interface ExerciseDefinition {
  language: ExerciseLanguage;
  instructions: string[];
  expected: string;
  files: ExerciseFile[];
  requirements: ExerciseRequirement[];
  hints: string[];
}

/* ---- Courses with lessons -------------------------------------------------- */

export interface LearningLesson extends Lesson {
  /** Unique within its course; used in URLs and progress records. */
  id: string;
  blocks: LessonBlock[];
  exercise?: ExerciseDefinition;
  quiz?: QuizDefinition;
}
export interface LearningModule extends CurriculumModule {
  lessons: LearningLesson[];
}
/** A catalogue course that also has lessons. Structurally still a `Course`. */
export interface LearningCourse extends Course {
  curriculum: LearningModule[];
}

/* ==========================================================================
   Student state: what a backend would store per student.
   Only facts are stored (what happened, and when). Percentages and statuses
   are always calculated from these facts in src/lib/progress.ts.
   ========================================================================== */

export interface StudentProfile {
  name: string;
  goal: string;
  joinedAt: string;
}
export interface EnrolmentRecord {
  enrolledAt: string;
  lastLessonId?: string;
  lastOpenedAt?: string;
}
export interface LessonRecord {
  openedAt: string;
  completedAt?: string;
}
export interface QuizRecord {
  attempts: number;
  bestScore: number;
  lastScore: number;
  total: number;
  passedAt?: string;
}
export interface ExerciseRecord {
  attempts: number;
  passedAt?: string;
  /** Student's saved code, one entry per file. */
  code?: string[];
}
export interface CertificateRecord {
  reference: string;
  courseSlug: string;
  courseTitle: string;
  studentName: string;
  issuedAt: string;
}

/** `lessons`, `quizzes` and `exercises` are keyed by `courseSlug/lessonId`. */
export interface StudentState {
  version: 1;
  profile: StudentProfile;
  enrolments: Record<string, EnrolmentRecord>;
  lessons: Record<string, LessonRecord>;
  quizzes: Record<string, QuizRecord>;
  exercises: Record<string, ExerciseRecord>;
  certificates: CertificateRecord[];
}
