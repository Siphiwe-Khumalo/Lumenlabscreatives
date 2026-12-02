import { categories } from '@/data/categories';
import { LEVELS } from '@/lib/filterCourses';
import type { Access, CategoryId, CourseFilters, Level } from '@/types/catalog';
import styles from './FilterPanel.module.css';

interface FilterPanelProps {
  /** Prefix keeps input ids unique when the panel is rendered twice (sidebar + mobile sheet). */
  idPrefix: string;
  filters: CourseFilters;
  counts: { categories: Record<CategoryId, number>; levels: Record<Level, number>; access: Record<Access, number> };
  onChange: (next: Partial<CourseFilters>) => void;
}

function toggle<T>(list: T[], value: T): T[] {
  return list.includes(value) ? list.filter((v) => v !== value) : [...list, value];
}

const accessOptions: { value: Access | 'all'; label: string }[] = [
  { value: 'all', label: 'All courses' },
  { value: 'free', label: 'Free' },
  { value: 'premium', label: 'Premium' },
];

export function FilterPanel({ idPrefix, filters, counts, onChange }: FilterPanelProps) {
  return (
    <div className={styles.panel}>
      <fieldset className={styles.group}>
        <legend className={styles.legend}>Learning area</legend>
        {categories.map((c) => {
          const id = `${idPrefix}-cat-${c.id}`;
          return (
            <div key={c.id} className={`${styles.option} tone-${c.tone}`}>
              <input
                id={id}
                type="checkbox"
                className={styles.checkbox}
                checked={filters.categories.includes(c.id)}
                onChange={() => onChange({ categories: toggle(filters.categories, c.id) })}
              />
              <label htmlFor={id} className={styles.label}>
                <span className={styles.swatch} aria-hidden="true" />
                {c.name}
                <span className={styles.count}>{counts.categories[c.id]}</span>
              </label>
            </div>
          );
        })}
      </fieldset>

      <fieldset className={styles.group}>
        <legend className={styles.legend}>Difficulty</legend>
        {LEVELS.map((level) => {
          const id = `${idPrefix}-level-${level}`;
          return (
            <div key={level} className={styles.option}>
              <input
                id={id}
                type="checkbox"
                className={styles.checkbox}
                checked={filters.levels.includes(level)}
                onChange={() => onChange({ levels: toggle(filters.levels, level) })}
              />
              <label htmlFor={id} className={styles.label}>
                {level}
                <span className={styles.count}>{counts.levels[level]}</span>
              </label>
            </div>
          );
        })}
      </fieldset>

      <fieldset className={styles.group}>
        <legend className={styles.legend}>Access</legend>
        {accessOptions.map((opt) => {
          const id = `${idPrefix}-access-${opt.value}`;
          return (
            <div key={opt.value} className={styles.option}>
              <input
                id={id}
                type="radio"
                name={`${idPrefix}-access`}
                className={styles.radio}
                checked={filters.access === opt.value}
                onChange={() => onChange({ access: opt.value })}
              />
              <label htmlFor={id} className={styles.label}>
                {opt.label}
                {opt.value !== 'all' && <span className={styles.count}>{counts.access[opt.value]}</span>}
              </label>
            </div>
          );
        })}
      </fieldset>
    </div>
  );
}
