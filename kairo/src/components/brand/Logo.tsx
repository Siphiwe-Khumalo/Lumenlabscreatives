import styles from './Logo.module.css';

interface LogoProps {
  /** Show `learn(); build(); repeat();` beneath the wordmark. */
  withTagline?: boolean;
  /** `inverse` for dark backgrounds. */
  tone?: 'default' | 'inverse';
  size?: 'sm' | 'md' | 'lg';
  className?: string;
}

/**
 * KAIRO wordmark. The graduation cap is drawn on top of the real "O" glyph
 * (not a replacement for it) and is positioned in `em`, so it rests on the
 * letter at every size.
 *
 * If a final logo asset is supplied, swap the markup here; every page uses
 * this component, so the change is made in one place.
 */
export function Logo({ withTagline = false, tone = 'default', size = 'md', className = '' }: LogoProps) {
  return (
    <span className={`${styles.logo} ${styles[tone]} ${styles[size]} ${className}`}>
      <span className={styles.word} aria-hidden="true">
        KAIR
        <span className={styles.o}>
          O
          <GraduationCap className={styles.cap} />
        </span>
      </span>
      <span className="visually-hidden">KAIRO</span>
      {withTagline && (
        <span className={styles.tagline} aria-hidden="true">
          learn(); build(); repeat();
        </span>
      )}
    </span>
  );
}

function GraduationCap({ className }: { className?: string }) {
  return (
    <svg className={className} viewBox="0 0 48 30" aria-hidden="true" focusable="false">
      {/* skull cap (sits on the O) */}
      <path className="cap-body" d="M12.5 12.5v7.2c0 2.7 5.2 4.8 11.5 4.8s11.5-2.1 11.5-4.8v-7.2L24 17.4z" />
      {/* mortarboard */}
      <path className="cap-board" d="M24 2.2 46 10.4 24 18.6 2 10.4z" />
      {/* tassel */}
      <path className="cap-tassel-cord" d="M24 10.4 40.2 13.6v8.6" fill="none" strokeWidth="1.6" strokeLinecap="round" />
      <path className="cap-tassel" d="M38.6 21.2h3.2l.8 5.4h-4.8z" />
      <circle className="cap-button" cx="24" cy="10.4" r="1.6" />
    </svg>
  );
}
