import { isCategoryId } from '@/data/categories';
import type { Access, CourseFilters, CourseWithMeta, Level, SortKey } from '@/types/catalog';

export const LEVELS: Level[] = ['Beginner', 'Intermediate', 'Advanced'];
export const SORT_OPTIONS: { value: SortKey; label: string }[] = [
  { value: 'recommended', label: 'Recommended' },
  { value: 'title', label: 'Title (A–Z)' },
  { value: 'shortest', label: 'Shortest first' },
  { value: 'longest', label: 'Longest first' },
];

export const DEFAULT_FILTERS: CourseFilters = {
  query: '',
  categories: [],
  levels: [],
  access: 'all',
  sort: 'recommended',
};

const levelRank: Record<Level, number> = { Beginner: 0, Intermediate: 1, Advanced: 2 };

function normalise(text: string): string {
  return text.toLowerCase().normalize('NFKD').replace(/[̀-ͯ]/g, '');
}

/** Every word in the query must appear somewhere in the course's searchable text. */
function matchesQuery(course: CourseWithMeta, query: string): boolean {
  const terms = normalise(query).split(/\s+/).filter(Boolean);
  if (terms.length === 0) return true;
  const haystack = normalise(
    [course.title, course.summary, course.description, course.categoryInfo.name, course.level, ...course.skills].join(' '),
  );
  return terms.every((term) => haystack.includes(term));
}

export function filterCourses(courses: CourseWithMeta[], filters: CourseFilters): CourseWithMeta[] {
  const result = courses.filter(
    (course) =>
      (filters.categories.length === 0 || filters.categories.includes(course.category)) &&
      (filters.levels.length === 0 || filters.levels.includes(course.level)) &&
      (filters.access === 'all' || course.access === filters.access) &&
      matchesQuery(course, filters.query),
  );

  switch (filters.sort) {
    case 'title':
      return result.sort((a, b) => a.title.localeCompare(b.title));
    case 'shortest':
      return result.sort((a, b) => a.totalMinutes - b.totalMinutes);
    case 'longest':
      return result.sort((a, b) => b.totalMinutes - a.totalMinutes);
    default:
      // Recommended: featured first, then gentlest level, then free before premium.
      return result.sort(
        (a, b) =>
          Number(!!b.featured) - Number(!!a.featured) ||
          levelRank[a.level] - levelRank[b.level] ||
          Number(a.access === 'premium') - Number(b.access === 'premium'),
      );
  }
}

export function countActiveFilters(filters: CourseFilters): number {
  return filters.categories.length + filters.levels.length + (filters.access === 'all' ? 0 : 1);
}

/* ---- URL <-> filters ------------------------------------------------------ */

export function filtersFromParams(params: URLSearchParams): CourseFilters {
  const access = params.get('access');
  const sort = params.get('sort');
  return {
    query: params.get('q') ?? '',
    categories: params.getAll('category').filter(isCategoryId),
    levels: params.getAll('level').filter((v): v is Level => (LEVELS as string[]).includes(v)),
    access: access === 'free' || access === 'premium' ? (access as Access) : 'all',
    sort: SORT_OPTIONS.some((o) => o.value === sort) ? (sort as SortKey) : 'recommended',
  };
}

export function filtersToParams(filters: CourseFilters): URLSearchParams {
  const params = new URLSearchParams();
  if (filters.query.trim()) params.set('q', filters.query);
  filters.categories.forEach((c) => params.append('category', c));
  filters.levels.forEach((l) => params.append('level', l));
  if (filters.access !== 'all') params.set('access', filters.access);
  if (filters.sort !== 'recommended') params.set('sort', filters.sort);
  return params;
}
