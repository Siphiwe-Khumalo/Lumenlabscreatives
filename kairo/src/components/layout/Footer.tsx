import { Link } from 'react-router';
import { Logo } from '@/components/brand/Logo';
import { categories } from '@/data/categories';
import { primaryNav } from './navigation';
import styles from './Footer.module.css';

const socialChannels = ['LinkedIn', 'YouTube', 'Instagram', 'X'];

export function Footer() {
  return (
    <footer className={styles.footer}>
      <div className={`container ${styles.grid}`}>
        <div className={styles.brandCol}>
          <Link to="/" className={styles.brandLink} aria-label="KAIRO home">
            <Logo tone="inverse" withTagline />
          </Link>
          <p className={styles.mission}>
            Practical, structured courses that help beginners and aspiring professionals build real digital skills.
          </p>
        </div>

        <nav className={styles.col} aria-labelledby="footer-explore">
          <h2 id="footer-explore" className={styles.heading}>Explore</h2>
          <ul>
            {primaryNav.map((item) => (
              <li key={item.to}><Link to={item.to}>{item.label}</Link></li>
            ))}
            <li><Link to="/courses?access=free">Free courses</Link></li>
          </ul>
        </nav>

        <nav className={styles.col} aria-labelledby="footer-areas">
          <h2 id="footer-areas" className={styles.heading}>Learning areas</h2>
          <ul>
            {categories.map((c) => (
              <li key={c.id}><Link to={`/courses?category=${c.id}`}>{c.name}</Link></li>
            ))}
          </ul>
        </nav>

        <div className={styles.col}>
          <h2 className={styles.heading}>Contact</h2>
          <ul className={styles.placeholderList}>
            <li>Email: <span className={styles.tbc}>to be confirmed</span></li>
            <li>Support: <span className={styles.tbc}>to be confirmed</span></li>
          </ul>
          <h2 className={`${styles.heading} ${styles.socialHeading}`}>Follow KAIRO</h2>
          <ul className={styles.social} aria-label="Social channels (to be confirmed)">
            {socialChannels.map((name) => (
              <li key={name} className={styles.socialItem}>{name}</li>
            ))}
          </ul>
          <p className={styles.tbcNote}>Social channels to be confirmed.</p>
        </div>
      </div>

      <div className={`container ${styles.bottom}`}>
        <p>© {new Date().getFullYear()} KAIRO. All rights reserved.</p>
        <p>Preview build: courses and instructors shown are samples.</p>
      </div>
    </footer>
  );
}
