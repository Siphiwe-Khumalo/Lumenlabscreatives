import { ArrowRight, BookOpenText, Compass, Hammer, Repeat, SquareTerminal, Sprout, Route, MousePointerClick } from 'lucide-react';
import { ButtonLink } from '@/components/ui/Button';
import { SectionHeader } from '@/components/ui/SectionHeader';
import { CategoryCard } from '@/components/course/CategoryCard';
import { CourseGrid, CourseGridSkeleton } from '@/components/course/CourseGrid';
import { PathCard } from '@/components/course/PathCard';
import { HeroVisual } from '@/components/home/HeroVisual';
import { LoadingAnnouncement, Skeleton } from '@/components/ui/Skeleton';
import { useResource } from '@/hooks/useResource';
import { useDocumentTitle } from '@/hooks/useDocumentTitle';
import { catalogService } from '@/services/catalogService';
import styles from './HomePage.module.css';

const steps = [
  {
    fn: 'discover()',
    title: 'Find your starting point',
    text: 'Pick a single course or follow a learning path matched to your goal and experience.',
    icon: Compass,
  },
  {
    fn: 'learn()',
    title: 'Learn in short lessons',
    text: 'Bite-sized videos and readings explain one idea at a time, in plain language.',
    icon: BookOpenText,
  },
  {
    fn: 'practise()',
    title: 'Practise straight away',
    text: 'Apply every concept with hands-on exercises and quick quizzes that check your understanding.',
    icon: SquareTerminal,
  },
  {
    fn: 'build()',
    title: 'Build something real',
    text: 'Finish each course with a practical project you can keep, show and build on.',
    icon: Hammer,
  },
];

const promises = [
  { icon: Sprout, label: 'Beginner-friendly from lesson one' },
  { icon: MousePointerClick, label: 'Hands-on exercises in every course' },
  { icon: Route, label: 'Clear paths from first steps to job-ready skills' },
];

export function HomePage() {
  useDocumentTitle();
  const categoriesRes = useResource('categories', catalogService.listCategories);
  const featuredRes = useResource('featured', catalogService.listFeaturedCourses);
  const pathsRes = useResource('paths', catalogService.listPaths);

  return (
    <>
      {/* ------------------------------------------------------------ Hero */}
      <section className={styles.hero} aria-labelledby="hero-title">
        <div className={`container ${styles.heroGrid}`}>
          <div className={styles.heroText}>
            <p className={styles.tagline} aria-label="KAIRO tagline: learn, build, repeat">
              <span>learn();</span>
              <span>build();</span>
              <span>repeat();</span>
            </p>
            <h1 id="hero-title" className={styles.heroTitle}>
              Build <span className={styles.highlight}>real tech skills</span>, one lesson at a time.
            </h1>
            <p className={styles.heroLead}>
              KAIRO helps beginners and aspiring professionals learn software development, cybersecurity, networking
              and cloud computing through short lessons and hands-on practice, so you build something real from day one.
            </p>
            <div className={styles.heroActions}>
              <ButtonLink to="/courses" size="lg" iconEnd={<ArrowRight aria-hidden="true" />}>
                Explore Courses
              </ButtonLink>
              <ButtonLink to="/get-started" size="lg" variant="secondary">
                Start Learning
              </ButtonLink>
            </div>
            <ul className={styles.promises}>
              {promises.map(({ icon: Icon, label }) => (
                <li key={label}>
                  <Icon aria-hidden="true" />
                  {label}
                </li>
              ))}
            </ul>
          </div>
          <div className={styles.heroVisual}>
            <HeroVisual />
          </div>
        </div>
      </section>

      {/* ------------------------------------------------------ Categories */}
      <section className={styles.section} aria-labelledby="areas-title">
        <div className="container">
          <SectionHeader
            id="areas-title"
            eyebrow="// learning areas"
            title="What do you want to learn?"
            description="Five areas that cover the core of modern IT. Each one starts at the beginning."
          />
          {categoriesRes.status === 'success' ? (
            <ul className={styles.categoryGrid}>
              {categoriesRes.data.map((category) => (
                <li key={category.id}>
                  <CategoryCard category={category} courseCount={category.courseCount} />
                </li>
              ))}
            </ul>
          ) : (
            <ul className={styles.categoryGrid} aria-hidden="true">
              {Array.from({ length: 5 }, (_, i) => (
                <li key={i}><Skeleton height="210px" radius="var(--r-md)" /></li>
              ))}
            </ul>
          )}
        </div>
      </section>

      {/* -------------------------------------------------------- Featured */}
      <section className={`${styles.section} ${styles.sectionTint}`} aria-labelledby="featured-title">
        <div className="container">
          <SectionHeader
            id="featured-title"
            eyebrow="// featured courses"
            title="Good places to start"
            description="Hand-picked first courses from each learning area. Most are free."
            action={
              <ButtonLink to="/courses" variant="secondary" iconEnd={<ArrowRight aria-hidden="true" />}>
                Browse all courses
              </ButtonLink>
            }
          />
          {featuredRes.status === 'success' ? (
            <CourseGrid courses={featuredRes.data} />
          ) : (
            <>
              <LoadingAnnouncement label="Loading featured courses" />
              <CourseGridSkeleton count={6} />
            </>
          )}
        </div>
      </section>

      {/* ---------------------------------------------------- How it works */}
      <section className={styles.section} aria-labelledby="how-title">
        <div className="container">
          <SectionHeader
            id="how-title"
            eyebrow="// how KAIRO works"
            title="A simple loop that actually sticks"
            description="Every course follows the same rhythm, so you always know what comes next."
          />
          <ol className={styles.steps}>
            {steps.map(({ fn, title, text, icon: Icon }, index) => (
              <li key={fn} className={styles.step}>
                <div className={styles.stepHead}>
                  <span className={styles.stepIcon}><Icon aria-hidden="true" /></span>
                  <span className={styles.stepNo} aria-hidden="true">{String(index + 1).padStart(2, '0')}</span>
                </div>
                <code className={styles.stepFn}>{fn}</code>
                <h3 className={styles.stepTitle}>{title}</h3>
                <p className={styles.stepText}>{text}</p>
              </li>
            ))}
          </ol>
          <p className={styles.repeat}>
            <Repeat aria-hidden="true" />
            <span>
              Then <code>repeat();</code> with the next course in your path.
            </span>
          </p>
        </div>
      </section>

      {/* ---------------------------------------------------------- Paths */}
      <section className={`${styles.section} ${styles.sectionTint}`} aria-labelledby="paths-title">
        <div className="container">
          <SectionHeader
            id="paths-title"
            eyebrow="// learning paths"
            title="Follow a path, not a guess"
            description="Structured journeys that put the right courses in the right order, from your first lesson onwards."
            action={
              <ButtonLink to="/paths" variant="secondary" iconEnd={<ArrowRight aria-hidden="true" />}>
                See all paths
              </ButtonLink>
            }
          />
          {pathsRes.status === 'success' ? (
            <ul className={styles.pathGrid}>
              {pathsRes.data.map((path) => (
                <li key={path.slug}><PathCard path={path} /></li>
              ))}
            </ul>
          ) : (
            <ul className={styles.pathGrid} aria-hidden="true">
              {Array.from({ length: 4 }, (_, i) => (
                <li key={i}><Skeleton height="320px" radius="var(--r-lg)" /></li>
              ))}
            </ul>
          )}
        </div>
      </section>

      {/* ------------------------------------------------------------ CTA */}
      <section className={styles.ctaSection} aria-labelledby="cta-title">
        <div className="container">
          <div className={styles.cta}>
            <div className={styles.ctaText}>
              <p className={styles.ctaCode} aria-hidden="true">
                <span>while</span> (curious) {'{'} learn(); build(); repeat(); {'}'}
              </p>
              <h2 id="cta-title" className={styles.ctaTitle}>Your first lesson is the easiest one to start.</h2>
              <p className={styles.ctaLead}>
                Pick a free course and see how KAIRO works. No experience needed, just curiosity.
              </p>
            </div>
            <div className={styles.ctaActions}>
              <ButtonLink to="/get-started" variant="light" size="lg" iconEnd={<ArrowRight aria-hidden="true" />}>
                Start Learning
              </ButtonLink>
              <ButtonLink to="/courses?access=free" variant="dark" size="lg" className={styles.ctaGhost}>
                Browse free courses
              </ButtonLink>
            </div>
          </div>
        </div>
      </section>
    </>
  );
}
