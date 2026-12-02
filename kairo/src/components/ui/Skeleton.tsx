import styles from './Skeleton.module.css';

export function Skeleton({ width = '100%', height = '1em', radius }: { width?: string; height?: string; radius?: string }) {
  return <span className={styles.skeleton} style={{ width, height, borderRadius: radius }} aria-hidden="true" />;
}

/** Placeholder with the same footprint as a CourseCard. */
export function CourseCardSkeleton() {
  return (
    <div className={styles.card} aria-hidden="true">
      <Skeleton height="132px" radius="0" />
      <div className={styles.body}>
        <Skeleton width="40%" height="0.9em" />
        <Skeleton width="85%" height="1.3em" />
        <Skeleton width="100%" />
        <Skeleton width="70%" />
        <div className={styles.row}>
          <Skeleton width="30%" />
          <Skeleton width="20%" />
        </div>
      </div>
    </div>
  );
}

/** Announces loading to assistive tech while visual skeletons are shown. */
export function LoadingAnnouncement({ label }: { label: string }) {
  return (
    <p role="status" className="visually-hidden">
      {label}
    </p>
  );
}
