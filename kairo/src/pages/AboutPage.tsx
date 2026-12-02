import { ArrowRight, Footprints, Hammer, HeartHandshake, ListOrdered, Repeat, BookOpenText } from 'lucide-react';
import { Link } from 'react-router';
import { PageHeader } from '@/components/layout/PageHeader';
import { ButtonLink } from '@/components/ui/Button';
import { CategoryIcon } from '@/components/ui/CategoryIcon';
import { categories } from '@/data/categories';
import { useDocumentTitle } from '@/hooks/useDocumentTitle';
import styles from './AboutPage.module.css';

const loop = [
  { code: 'learn();', icon: BookOpenText, title: 'Learn', text: 'Short, focused lessons explain one idea at a time, in plain language, with no assumed knowledge.' },
  { code: 'build();', icon: Hammer, title: 'Build', text: 'Every concept is followed by practice: exercises, quizzes and projects that turn knowledge into skill.' },
  { code: 'repeat();', icon: Repeat, title: 'Repeat', text: 'Each course leads to the next. Steady repetition is how beginners become confident professionals.' },
];

const principles = [
  { icon: Footprints, title: 'Beginner-first', text: 'We start at the beginning and explain jargon when it first appears.' },
  { icon: Hammer, title: 'Practical over theoretical', text: 'If a lesson doesn’t help you do something, it doesn’t belong in the course.' },
  { icon: ListOrdered, title: 'Structured, not overwhelming', text: 'Clear paths and modules mean you always know what to learn next.' },
  { icon: HeartHandshake, title: 'Honest and encouraging', text: 'No hype or inflated promises, just steady progress you can see.' },
];

export function AboutPage() {
  useDocumentTitle('About');
  return (
    <>
      <PageHeader
        eyebrow="// about KAIRO"
        title="Learning that turns into doing"
        description="KAIRO is an online learning platform that makes technical and digital skills accessible to beginners and aspiring professionals through structured, interactive courses."
      />

      <section className={`container ${styles.section}`} aria-labelledby="loop-title">
        <div className={styles.split}>
          <div className={styles.splitText}>
            <p className="eyebrow">// our approach</p>
            <h2 id="loop-title" className={styles.h2}>
              Our name for it is <code className={styles.inlineCode}>learn(); build(); repeat();</code>
            </h2>
            <p className={styles.lead}>
              Tech skills are learned by doing. Our tagline is written as code because it describes exactly how
              every KAIRO course works.
            </p>
          </div>
          <ol className={styles.loop}>
            {loop.map(({ code, icon: Icon, title, text }) => (
              <li key={code}>
                <span className={styles.loopIcon}><Icon aria-hidden="true" /></span>
                <div>
                  <code className={styles.loopCode}>{code}</code>
                  <h3 className={styles.h3}>{title}</h3>
                  <p>{text}</p>
                </div>
              </li>
            ))}
          </ol>
        </div>
      </section>

      <section className={styles.tint} aria-labelledby="principles-title">
        <div className={`container ${styles.section}`}>
          <p className="eyebrow">// what we believe</p>
          <h2 id="principles-title" className={styles.h2}>Principles behind every course</h2>
          <ul className={styles.principles}>
            {principles.map(({ icon: Icon, title, text }) => (
              <li key={title}>
                <Icon aria-hidden="true" />
                <h3 className={styles.h3}>{title}</h3>
                <p>{text}</p>
              </li>
            ))}
          </ul>
        </div>
      </section>

      <section className={`container ${styles.section}`} aria-labelledby="areas-title">
        <p className="eyebrow">// what you can learn</p>
        <h2 id="areas-title" className={styles.h2}>Five learning areas, and growing</h2>
        <p className={styles.lead}>
          We’re starting with the foundations of modern IT. More areas and courses will follow as the platform grows.
        </p>
        <ul className={styles.areas}>
          {categories.map((c) => (
            <li key={c.id}>
              <Link to={`/courses?category=${c.id}`} className={`${styles.area} tone-${c.tone}`}>
                <CategoryIcon id={c.id} />
                {c.name}
                <ArrowRight aria-hidden="true" className={styles.areaArrow} />
              </Link>
            </li>
          ))}
        </ul>
      </section>

      <section className="container" aria-labelledby="status-title">
        <div className={styles.status}>
          <div>
            <h2 id="status-title" className={styles.h2}>Where KAIRO is today</h2>
            <p>
              KAIRO is in early development. This preview shows our course catalogue, learning paths and course
              structure. Courses and instructor profiles are samples while we prepare for launch, and student
              accounts, enrolment and Premium access are coming next.
            </p>
          </div>
          <ButtonLink to="/courses" iconEnd={<ArrowRight aria-hidden="true" />}>Explore the catalogue</ButtonLink>
        </div>
      </section>
    </>
  );
}
