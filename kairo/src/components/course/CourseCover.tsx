import { CategoryIcon } from '@/components/ui/CategoryIcon';
import type { CourseWithMeta } from '@/types/catalog';
import styles from './CourseCover.module.css';

/**
 * Generated course artwork: category colour, a code-style label and the
 * category glyph. No image files, so nothing can break, and it stays on-brand
 * until real course artwork exists.
 */
export function CourseCover({ course, size = 'card' }: { course: CourseWithMeta; size?: 'card' | 'hero' }) {
  return (
    <div className={`${styles.cover} ${styles[size]} tone-${course.categoryInfo.tone}`} aria-hidden="true">
      <span className={styles.label}>{course.categoryInfo.codeLabel}</span>
      <span className={styles.glyph}>
        <CategoryIcon id={course.category} strokeWidth={1.75} />
      </span>
      <span className={styles.fn}>{toFunctionName(course.title)}</span>
    </div>
  );
}

/** "Web Foundations: HTML & CSS" -> "webFoundations()" */
function toFunctionName(title: string): string {
  const words = title.replace(/[^a-zA-Z0-9 ]/g, ' ').split(/\s+/).filter(Boolean).slice(0, 2);
  return (
    words.map((w, i) => (i === 0 ? w.toLowerCase() : w[0].toUpperCase() + w.slice(1).toLowerCase())).join('') + '()'
  );
}
