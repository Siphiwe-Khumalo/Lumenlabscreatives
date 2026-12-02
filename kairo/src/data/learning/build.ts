/** Small helpers that keep course content files readable. They only create plain data. */
import type {
  CodeLanguage,
  ExerciseDefinition,
  LearningLesson,
  LearningModule,
  LessonBlock,
  MultipleChoiceQuestion,
  QuizQuestion,
  TrueFalseQuestion,
} from '@/types/learning';

/* ---- Blocks ---- */
export const h = (text: string): LessonBlock => ({ kind: 'heading', text });
export const p = (text: string): LessonBlock => ({ kind: 'text', text });
export const ul = (...items: string[]): LessonBlock => ({ kind: 'list', items });
export const ol = (...items: string[]): LessonBlock => ({ kind: 'list', items, ordered: true });
export const code = (language: CodeLanguage, source: string, caption?: string): LessonBlock => ({
  kind: 'code',
  language,
  code: source.trim(),
  caption,
});
export const note = (title: string, text: string): LessonBlock => ({ kind: 'note', title, text });
export const table = (caption: string, head: string[], ...rows: string[][]): LessonBlock => ({ kind: 'table', caption, head, rows });
export const flow = (caption: string, ...steps: [title: string, text?: string][]): LessonBlock => ({
  kind: 'diagram',
  caption,
  diagram: { type: 'flow', steps: steps.map(([title, text]) => ({ title, text })) },
});
export const layers = (caption: string, ...items: [title: string, text?: string][]): LessonBlock => ({
  kind: 'diagram',
  caption,
  diagram: { type: 'layers', layers: items.map(([title, text]) => ({ title, text })) },
});
export const boxModel = (caption: string): LessonBlock => ({ kind: 'diagram', caption, diagram: { type: 'box-model' } });
export const takeaways = (...items: string[]): LessonBlock => ({ kind: 'takeaways', items });
export const task = (title: string, ...steps: string[]): LessonBlock => ({ kind: 'task', title, steps });
export const check = (question: QuizQuestion): LessonBlock => ({ kind: 'check', question });

/* ---- Questions ---- */
export const mc = (
  id: string,
  prompt: string,
  options: string[],
  answer: number,
  explanation: string,
): MultipleChoiceQuestion => ({ id, type: 'multiple-choice', prompt, options, answer, explanation });

export const tf = (id: string, prompt: string, answer: boolean, explanation: string): TrueFalseQuestion => ({
  id,
  type: 'true-false',
  prompt,
  answer,
  explanation,
});

/* ---- Lessons and modules ---- */
export const reading = (id: string, title: string, minutes: number, ...blocks: LessonBlock[]): LearningLesson => ({
  id,
  title,
  type: 'reading',
  minutes,
  blocks,
});
/** A lesson whose practice is a hands-on task away from the code editor. */
export const practice = (id: string, title: string, minutes: number, ...blocks: LessonBlock[]): LearningLesson => ({
  id,
  title,
  type: 'exercise',
  minutes,
  blocks,
});
export const coding = (
  id: string,
  title: string,
  minutes: number,
  blocks: LessonBlock[],
  exercise: ExerciseDefinition,
  type: 'exercise' | 'project' = 'exercise',
): LearningLesson => ({ id, title, type, minutes, blocks, exercise });
export const quiz = (id: string, title: string, minutes: number, ...questions: QuizQuestion[]): LearningLesson => ({
  id,
  title,
  type: 'quiz',
  minutes,
  blocks: [],
  quiz: { questions },
});
export const mod = (title: string, summary: string, ...lessons: LearningLesson[]): LearningModule => ({ title, summary, lessons });
