import { Link } from 'react-router';
import { ArrowRight } from 'lucide-react';
import { CategoryIcon } from '@/components/ui/CategoryIcon';
import { pluralise } from '@/lib/format';
import type { Category } from '@/types/catalog';
import styles from './CategoryCard.module.css';

export function CategoryCard({ category, courseCount }: { category: Category; courseCount: number }) {
  return (
    <Link to={`/courses?category=${category.id}`} className={`${styles.card} tone-${category.tone}`}>
      <span className={styles.icon}>
        <CategoryIcon id={category.id} strokeWidth={2} />
      </span>
      <span className={styles.text}>
        <span className={styles.name}>{category.name}</span>
        <span className={styles.description}>{category.description}</span>
      </span>
      <span className={styles.count}>
        {courseCount > 0 ? pluralise(courseCount, 'course') : 'Coming soon'}
        <ArrowRight aria-hidden="true" />
      </span>
    </Link>
  );
}
