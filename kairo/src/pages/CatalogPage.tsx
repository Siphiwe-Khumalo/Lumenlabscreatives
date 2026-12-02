import { useEffect, useMemo, useRef, useState } from 'react';
import { useSearchParams } from 'react-router';
import { RotateCcw, SearchX, SlidersHorizontal, TriangleAlert, X } from 'lucide-react';
import { PageHeader } from '@/components/layout/PageHeader';
import { Button } from '@/components/ui/Button';
import { EmptyState } from '@/components/ui/EmptyState';
import { LoadingAnnouncement } from '@/components/ui/Skeleton';
import { CourseGrid, CourseGridSkeleton } from '@/components/course/CourseGrid';
import { SearchInput } from '@/components/catalog/SearchInput';
import { FilterPanel } from '@/components/catalog/FilterPanel';
import { FilterSheet } from '@/components/catalog/FilterSheet';
import { categories, getCategory } from '@/data/categories';
import { useResource } from '@/hooks/useResource';
import { useDocumentTitle } from '@/hooks/useDocumentTitle';
import { catalogService } from '@/services/catalogService';
import {
  LEVELS,
  SORT_OPTIONS,
  countActiveFilters,
  filterCourses,
  filtersFromParams,
  filtersToParams,
} from '@/lib/filterCourses';
import { pluralise } from '@/lib/format';
import type { Access, CategoryId, CourseFilters, CourseWithMeta, Level, SortKey } from '@/types/catalog';
import styles from './CatalogPage.module.css';

const SEARCH_DEBOUNCE_MS = 250;

export function CatalogPage() {
  useDocumentTitle('Explore Courses');
  const [params, setParams] = useSearchParams();
  const parsedFilters = useMemo(() => filtersFromParams(params), [params]);
  // Router updates land in a transition; show the user's change immediately
  // (optimistic) until the URL catches up, so controls never flicker back.
  // The optimistic value only applies while the URL is still the one it was made from;
  // as soon as the URL moves (to the new filters, or via Back), the URL wins.
  const search = params.toString();
  const [pending, setPending] = useState<{ from: string; filters: CourseFilters } | null>(null);
  const urlFilters = pending && pending.from === search ? pending.filters : parsedFilters;
  useEffect(() => {
    if (pending && pending.from !== search) setPending(null);
  }, [search, pending]);
  useEffect(() => {
    // Back/forward can return to the exact URL the optimistic value came from.
    const clear = () => setPending(null);
    window.addEventListener('popstate', clear);
    return () => window.removeEventListener('popstate', clear);
  }, []);
  const coursesRes = useResource('courses', catalogService.listCourses);
  const [sheetOpen, setSheetOpen] = useState(false);

  // Search text is local for instant results, and written to the URL after a pause.
  const [query, setQuery] = useState(urlFilters.query);
  const lastWritten = useRef(urlFilters.query);
  useEffect(() => {
    // URL changed from outside (link, back button): adopt it.
    if (urlFilters.query !== lastWritten.current) {
      lastWritten.current = urlFilters.query;
      setQuery(urlFilters.query);
    }
  }, [urlFilters.query]);
  useEffect(() => {
    if (query === urlFilters.query) return;
    const timer = setTimeout(() => {
      lastWritten.current = query;
      setParams(filtersToParams({ ...urlFilters, query }), { replace: true, preventScrollReset: true });
    }, SEARCH_DEBOUNCE_MS);
    return () => clearTimeout(timer);
  }, [query, urlFilters, setParams]);

  const filters: CourseFilters = { ...urlFilters, query };

  const update = (next: Partial<CourseFilters>) => {
    const merged = { ...filters, ...next };
    if (next.query !== undefined) lastWritten.current = next.query;
    setPending({ from: search, filters: merged });
    setParams(filtersToParams(merged), { preventScrollReset: true });
  };
  const clearAll = () => {
    setQuery('');
    lastWritten.current = '';
    const cleared: CourseFilters = { ...filters, query: '', categories: [], levels: [], access: 'all' };
    setPending({ from: search, filters: cleared });
    setParams(filtersToParams(cleared), { preventScrollReset: true });
  };

  const all = coursesRes.data ?? [];
  const results = useMemo(() => filterCourses([...all], filters), [all, filters.query, filters.categories.join(), filters.levels.join(), filters.access, filters.sort]); // eslint-disable-line react-hooks/exhaustive-deps
  const counts = useMemo(() => facetCounts(all, filters), [all, filters.query, filters.categories.join(), filters.levels.join(), filters.access]); // eslint-disable-line react-hooks/exhaustive-deps

  // Outline-only courses never mix with the ones that can be started.
  const ready = results.filter((c) => c.available);
  const comingSoon = results.filter((c) => !c.available);

  const activeCount = countActiveFilters(filters);
  const hasAnyCriteria = activeCount > 0 || filters.query.trim() !== '';

  return (
    <>
      <PageHeader
        eyebrow="// explore courses"
        title="Find your next course"
        description="Search by topic or skill, then narrow down by learning area, difficulty and access."
      >
        <div className={styles.search}>
          <SearchInput id="catalog-search" value={query} onChange={setQuery} />
        </div>
      </PageHeader>

      <div className={`container ${styles.layout}`}>
        <aside className={styles.sidebar} aria-labelledby="filters-heading">
          <div className={styles.sidebarHead}>
            <h2 id="filters-heading" className={styles.sidebarTitle}>Filters</h2>
            {activeCount > 0 && (
              <button type="button" className={styles.textButton} onClick={clearAll}>Clear all</button>
            )}
          </div>
          <FilterPanel idPrefix="side" filters={filters} counts={counts} onChange={update} />
        </aside>

        <section className={styles.results} aria-labelledby="results-heading">
          <h2 id="results-heading" className="visually-hidden">Courses</h2>

          <div className={styles.toolbar}>
            <p className={styles.resultCount} role="status" aria-live="polite">
              {coursesRes.status === 'success' ? (
                <>
                  <strong>{pluralise(ready.length, 'course')}</strong>
                  {comingSoon.length > 0 && <> and {comingSoon.length} coming soon</>}
                  {filters.query.trim() && <> for “{filters.query.trim()}”</>}
                </>
              ) : coursesRes.status === 'loading' ? 'Loading courses…' : ''}
            </p>
            <div className={styles.toolbarActions}>
              <Button
                variant="secondary"
                size="sm"
                className={styles.filtersButton}
                iconStart={<SlidersHorizontal aria-hidden="true" />}
                onClick={() => setSheetOpen(true)}
                aria-haspopup="dialog"
              >
                Filters{activeCount > 0 ? ` (${activeCount})` : ''}
              </Button>
              <label className={styles.sort}>
                <span className={styles.sortLabel}>Sort</span>
                <select value={filters.sort} onChange={(e) => update({ sort: e.target.value as SortKey })}>
                  {SORT_OPTIONS.map((o) => (
                    <option key={o.value} value={o.value}>{o.label}</option>
                  ))}
                </select>
              </label>
            </div>
          </div>

          {activeCount > 0 && <ActiveChips filters={filters} onChange={update} onClear={clearAll} />}

          {coursesRes.status === 'loading' && (
            <>
              <LoadingAnnouncement label="Loading courses" />
              <CourseGridSkeleton count={6} />
            </>
          )}

          {coursesRes.status === 'error' && (
            <EmptyState
              icon={<TriangleAlert />}
              title="We couldn’t load the courses"
              description={<p>Please check your connection and try again.</p>}
              actions={<Button onClick={coursesRes.retry}>Try again</Button>}
            />
          )}

          {coursesRes.status === 'success' && ready.length > 0 && <CourseGrid courses={ready} />}
          {coursesRes.status === 'success' && comingSoon.length > 0 && (
            <section className={ready.length > 0 ? styles.comingSoon : undefined} aria-labelledby="coming-soon-heading">
              <h2 id="coming-soon-heading" className={styles.comingSoonTitle}>Coming soon</h2>
              <p className={styles.comingSoonText}>
                {ready.length === 0 && 'No courses here can be started yet. '}
                These lessons are being prepared. You can preview what each course will cover.
              </p>
              <CourseGrid courses={comingSoon} />
            </section>
          )}

          {coursesRes.status === 'success' && results.length === 0 && (
            <EmptyState
              icon={<SearchX />}
              title="No courses match your search"
              description={
                <p>
                  {filters.query.trim()
                    ? <>Nothing matches “{filters.query.trim()}” with the current filters. Try a broader term such as “security” or “python”, or remove a filter.</>
                    : <>No courses match this combination of filters yet. Try removing one.</>}
                </p>
              }
              actions={
                hasAnyCriteria && (
                  <Button variant="secondary" iconStart={<RotateCcw aria-hidden="true" />} onClick={clearAll}>
                    Clear search and filters
                  </Button>
                )
              }
            />
          )}
        </section>
      </div>

      <FilterSheet
        open={sheetOpen}
        onClose={() => setSheetOpen(false)}
        resultCount={results.length}
        onClear={clearAll}
        canClear={activeCount > 0}
      >
        <FilterPanel idPrefix="sheet" filters={filters} counts={counts} onChange={update} />
      </FilterSheet>
    </>
  );
}

function ActiveChips({ filters, onChange, onClear }: { filters: CourseFilters; onChange: (n: Partial<CourseFilters>) => void; onClear: () => void }) {
  const chips: { key: string; label: string; remove: () => void }[] = [
    ...filters.categories.map((id) => ({
      key: id,
      label: getCategory(id).name,
      remove: () => onChange({ categories: filters.categories.filter((c) => c !== id) }),
    })),
    ...filters.levels.map((level) => ({
      key: level,
      label: level,
      remove: () => onChange({ levels: filters.levels.filter((l) => l !== level) }),
    })),
    ...(filters.access !== 'all'
      ? [{ key: 'access', label: filters.access === 'free' ? 'Free' : 'Premium', remove: () => onChange({ access: 'all' }) }]
      : []),
  ];
  return (
    <ul className={styles.chips} aria-label="Active filters">
      {chips.map((chip) => (
        <li key={chip.key}>
          <button type="button" className={styles.chip} onClick={chip.remove} aria-label={`Remove filter: ${chip.label}`}>
            {chip.label}
            <X aria-hidden="true" />
          </button>
        </li>
      ))}
      <li>
        <button type="button" className={styles.textButton} onClick={onClear}>Clear all</button>
      </li>
    </ul>
  );
}

/** Each facet counts courses matching every OTHER active filter, so numbers predict the result. */
function facetCounts(all: CourseWithMeta[], filters: CourseFilters) {
  const count = (f: CourseFilters) => filterCourses([...all], f).length;
  return {
    categories: Object.fromEntries(
      categories.map((c) => [c.id, count({ ...filters, categories: [c.id] })]),
    ) as Record<CategoryId, number>,
    levels: Object.fromEntries(LEVELS.map((l) => [l, count({ ...filters, levels: [l] })])) as Record<Level, number>,
    access: {
      free: count({ ...filters, access: 'free' }),
      premium: count({ ...filters, access: 'premium' }),
    } as Record<Access, number>,
  };
}
