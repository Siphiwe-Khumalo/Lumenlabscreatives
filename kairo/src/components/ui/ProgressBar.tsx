import styles from './ProgressBar.module.css';

interface ProgressBarProps {
  percent: number;
  /** Accessible name, e.g. "HTML Fundamentals progress". */
  label: string;
  /** Text beside the percentage, e.g. "3 of 6 lessons". */
  detail?: string;
  size?: 'sm' | 'md';
}

/** Progress is always shown as a bar and as text. */
export function ProgressBar({ percent, label, detail, size = 'md' }: ProgressBarProps) {
  return (
    <div className={styles.wrap}>
      <div
        className={`${styles.track} ${styles[size]}`}
        role="progressbar"
        aria-label={label}
        aria-valuenow={percent}
        aria-valuemin={0}
        aria-valuemax={100}
      >
        <span className={styles.fill} style={{ width: `${percent}%` }} />
      </div>
      <p className={styles.text}>
        {detail && <span>{detail}</span>}
        <strong>{percent}%</strong>
      </p>
    </div>
  );
}
