import type { Instructor } from '@/types/catalog';
import styles from './InstructorChip.module.css';

/** Small instructor line. Placeholder instructors are always labelled as such. */
export function InstructorChip({ instructor }: { instructor: Instructor }) {
  return (
    <span className={styles.chip}>
      <span className={styles.avatar} aria-hidden="true">{instructor.isPlaceholder ? '?' : initials(instructor.name)}</span>
      <span className={styles.name}>
        {instructor.isPlaceholder ? 'Instructor TBA' : instructor.name}
      </span>
    </span>
  );
}

export function initials(name: string) {
  return name.split(/\s+/).slice(0, 2).map((p) => p[0]?.toUpperCase()).join('');
}
