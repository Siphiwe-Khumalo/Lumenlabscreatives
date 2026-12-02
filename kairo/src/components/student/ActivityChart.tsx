import { pluralise } from '@/lib/format';
import type { ActivityDay } from '@/lib/progress';
import styles from './ActivityChart.module.css';

const dayName = new Intl.DateTimeFormat('en-ZA', { weekday: 'short', day: 'numeric', month: 'short' });
const initial = new Intl.DateTimeFormat('en-ZA', { weekday: 'narrow' });

/** Lessons completed per day. Single series, so the heading names it and no legend is needed. */
export function ActivityChart({ days }: { days: ActivityDay[] }) {
  const total = days.reduce((n, d) => n + d.lessons, 0);
  const top = Math.max(3, ...days.map((d) => d.lessons));

  return (
    <figure className={styles.figure}>
      <figcaption>
        <strong>{pluralise(total, 'lesson')}</strong> completed in the last {days.length} days
      </figcaption>
      <div className={styles.plot} aria-hidden="true">
        <span className={styles.max}>{top}</span>
        <ol className={styles.bars}>
          {days.map((day) => (
            <li key={day.date.toISOString()}>
              <span className={styles.tip}>{dayName.format(day.date)}: {pluralise(day.lessons, 'lesson')}</span>
              <span className={styles.slot}>
                {day.lessons > 0 && <span className={styles.bar} style={{ height: `${(day.lessons / top) * 100}%` }} />}
              </span>
              <span className={styles.label}>{initial.format(day.date)}</span>
            </li>
          ))}
        </ol>
      </div>
      <table className="visually-hidden">
        <caption>Lessons completed per day</caption>
        <thead><tr><th scope="col">Day</th><th scope="col">Lessons</th></tr></thead>
        <tbody>
          {days.map((day) => (
            <tr key={day.date.toISOString()}><td>{dayName.format(day.date)}</td><td>{day.lessons}</td></tr>
          ))}
        </tbody>
      </table>
    </figure>
  );
}
