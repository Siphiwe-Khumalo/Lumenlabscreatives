import type { ReactNode } from 'react';
import { Lock, Sparkles } from 'lucide-react';
import type { Access, CategoryTone, Level } from '@/types/catalog';
import styles from './Badge.module.css';

type Tone = CategoryTone | 'neutral' | 'brand' | 'premium' | 'placeholder';

export function Badge({ tone = 'neutral', children, icon }: { tone?: Tone; children: ReactNode; icon?: ReactNode }) {
  return (
    <span className={`${styles.badge} ${styles[tone]}`}>
      {icon}
      {children}
    </span>
  );
}

export function AccessBadge({ access }: { access: Access }) {
  return access === 'free' ? (
    <Badge tone="brand">Free</Badge>
  ) : (
    <Badge tone="premium" icon={<Sparkles aria-hidden="true" />}>
      Premium
    </Badge>
  );
}

/** For courses whose lessons are not ready: shown instead of the access badge. */
export function CourseBadge({ course }: { course: { available: boolean; access: Access } }) {
  return course.available ? <AccessBadge access={course.access} /> : <Badge tone="neutral">Coming soon</Badge>;
}

const levelBars: Record<Level, number> = { Beginner: 1, Intermediate: 2, Advanced: 3 };

/** Level shown with a three-bar meter so it is not conveyed by text alone. */
export function LevelBadge({ level }: { level: Level }) {
  const filled = levelBars[level];
  return (
    <span className={styles.level}>
      <span className={styles.bars} aria-hidden="true">
        {[1, 2, 3].map((n) => (
          <span key={n} className={n <= filled ? styles.barOn : styles.bar} />
        ))}
      </span>
      {level}
    </span>
  );
}

export function PremiumLockNote() {
  return (
    <span className={styles.lockNote}>
      <Lock aria-hidden="true" /> Premium content
    </span>
  );
}
