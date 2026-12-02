/**
 * Domain types for the KAIRO catalogue.
 *
 * These mirror the shapes a future API is expected to return, so pages and
 * components can stay the same when mock data is replaced by real endpoints.
 */

export type CategoryId =
  | 'software-development'
  | 'cybersecurity'
  | 'networking'
  | 'cloud-computing'
  | 'it-fundamentals';

/** Key into the --cat-* colour tokens in tokens.css. */
export type CategoryTone = 'software' | 'security' | 'networking' | 'cloud' | 'it';

export interface Category {
  id: CategoryId;
  name: string;
  shortName: string;
  /** Mono label shown on course covers, e.g. "// security". */
  codeLabel: string;
  description: string;
  tone: CategoryTone;
}

export type Level = 'Beginner' | 'Intermediate' | 'Advanced';
export type Access = 'free' | 'premium';
export type LessonType = 'video' | 'reading' | 'exercise' | 'quiz' | 'project';

export interface Lesson {
  title: string;
  type: LessonType;
  minutes: number;
}

export interface CurriculumModule {
  title: string;
  summary: string;
  lessons: Lesson[];
}

export interface Instructor {
  id: string;
  /** Display name. Placeholder until real instructors are confirmed. */
  name: string;
  role: string;
  bio: string;
  /** True while the profile is not a real, confirmed person. */
  isPlaceholder: boolean;
}

export interface Course {
  slug: string;
  title: string;
  /** One sentence for cards. */
  summary: string;
  /** Longer copy for the detail page. */
  description: string;
  category: CategoryId;
  level: Level;
  access: Access;
  instructorId: string;
  featured?: boolean;
  objectives: string[];
  skills: string[];
  prerequisites: string[];
  curriculum: CurriculumModule[];
}

export interface LearningPath {
  slug: string;
  title: string;
  tagline: string;
  description: string;
  /** What a learner should be able to do at the end. */
  outcome: string;
  tone: CategoryTone;
  icon: CategoryId;
  /** Ordered course slugs. */
  courses: string[];
}

/** Course with derived values the UI needs often. */
export interface CourseWithMeta extends Course {
  totalMinutes: number;
  lessonCount: number;
  categoryInfo: Category;
  instructor: Instructor;
  /** True when every lesson has content. Otherwise the course is "Coming soon". */
  available: boolean;
}

export type SortKey = 'recommended' | 'title' | 'shortest' | 'longest';

export interface CourseFilters {
  query: string;
  categories: CategoryId[];
  levels: Level[];
  access: Access | 'all';
  sort: SortKey;
}
