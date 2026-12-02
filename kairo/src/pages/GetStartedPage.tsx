import { useState } from 'react';
import { Link } from 'react-router';
import { ArrowRight, Compass, Info, RotateCcw } from 'lucide-react';
import { PageHeader } from '@/components/layout/PageHeader';
import { Button, ButtonLink } from '@/components/ui/Button';
import { CategoryIcon } from '@/components/ui/CategoryIcon';
import { CourseCard } from '@/components/course/CourseCard';
import { categories } from '@/data/categories';
import { useDocumentTitle } from '@/hooks/useDocumentTitle';
import { allPaths, findCourse, type PathWithCourses } from '@/lib/catalog';
import type { CategoryId, CourseWithMeta } from '@/types/catalog';
import styles from './GetStartedPage.module.css';

type Interest = CategoryId | 'unsure';
type Experience = 'new' | 'basics' | 'working';

const experienceOptions: { value: Experience; title: string; text: string }[] = [
  { value: 'new', title: 'I’m completely new', text: 'I’ve never studied this topic before.' },
  { value: 'basics', title: 'I know the basics', text: 'I’ve tried a tutorial or two and want structure.' },
  { value: 'working', title: 'I already work in tech', text: 'I want to add or deepen a specific skill.' },
];

/** Which path best fits each interest. IT Fundamentals and "unsure" start with the broadest foundation. */
const pathForInterest: Record<Interest, string | null> = {
  'software-development': 'become-a-web-developer',
  cybersecurity: 'start-your-cybersecurity-journey',
  networking: 'master-networking-fundamentals',
  'cloud-computing': 'begin-your-cloud-computing-journey',
  'it-fundamentals': 'master-networking-fundamentals',
  unsure: null,
};

function recommend(interest: Interest, experience: Experience): { path: PathWithCourses | null; course: CourseWithMeta } {
  const path = allPaths.find((p) => p.slug === pathForInterest[interest]) ?? null;
  if (!path) return { path: null, course: findCourse('introduction-to-computer-networks')! };
  if (experience === 'new') return { path, course: path.courseList[0] };
  // Some experience: skip ahead to the first course in this area that goes beyond the beginner level,
  // falling back to the first course in the area itself.
  const inArea = path.courseList.filter((c) => c.category === interest);
  const next = inArea.find((c) => c.level !== 'Beginner') ?? inArea[0] ?? path.courseList[0];
  return { path, course: next };
}

export function GetStartedPage() {
  useDocumentTitle('Get Started');
  const [interest, setInterest] = useState<Interest | null>(null);
  const [experience, setExperience] = useState<Experience | null>(null);
  const result = interest && experience ? recommend(interest, experience) : null;

  const reset = () => {
    setInterest(null);
    setExperience(null);
    document.getElementById('interest-title')?.scrollIntoView({ block: 'center' });
  };

  return (
    <>
      <PageHeader
        eyebrow="// start learning"
        title="Let’s find your first course"
        description="Answer two quick questions and we’ll suggest where to begin. It takes less than a minute."
      />

      <div className={`container ${styles.wrap}`}>
        <p className={styles.notice}>
          <Info aria-hidden="true" />
          Your answers stay in this browser tab only. Nothing is saved or sent anywhere.
        </p>

        <form className={styles.form} onSubmit={(e) => e.preventDefault()}>
          <fieldset className={styles.question}>
            <legend id="interest-title" className={styles.legend}>
              <span className={styles.qNo}>1</span> What would you like to learn?
            </legend>
            <div className={styles.options}>
              {categories.map((c) => (
                <label key={c.id} className={`${styles.option} tone-${c.tone}`}>
                  <input type="radio" name="interest" value={c.id} checked={interest === c.id} onChange={() => setInterest(c.id)} />
                  <span className={styles.optionIcon}><CategoryIcon id={c.id} /></span>
                  <span className={styles.optionTitle}>{c.name}</span>
                </label>
              ))}
              <label className={styles.option}>
                <input type="radio" name="interest" value="unsure" checked={interest === 'unsure'} onChange={() => setInterest('unsure')} />
                <span className={styles.optionIcon}><Compass aria-hidden="true" /></span>
                <span className={styles.optionTitle}>I’m not sure yet</span>
              </label>
            </div>
          </fieldset>

          <fieldset className={styles.question}>
            <legend className={styles.legend}>
              <span className={styles.qNo}>2</span> How much experience do you have?
            </legend>
            <div className={`${styles.options} ${styles.optionsWide}`}>
              {experienceOptions.map((o) => (
                <label key={o.value} className={styles.option}>
                  <input type="radio" name="experience" value={o.value} checked={experience === o.value} onChange={() => setExperience(o.value)} />
                  <span className={styles.optionTitle}>{o.title}</span>
                  <span className={styles.optionText}>{o.text}</span>
                </label>
              ))}
            </div>
          </fieldset>
        </form>

        <section className={styles.result} aria-labelledby="result-title" aria-live="polite">
          {result ? (
            <>
              <div className={styles.resultHead}>
                <div>
                  <p className="eyebrow">// your starting point</p>
                  <h2 id="result-title" className={styles.resultTitle}>We suggest starting here</h2>
                </div>
                <Button variant="ghost" size="sm" iconStart={<RotateCcw aria-hidden="true" />} onClick={reset}>
                  Start over
                </Button>
              </div>
              <div className={styles.resultGrid}>
                <CourseCard course={result.course} />
                <div className={styles.resultSide}>
                  {result.path ? (
                    <>
                      <p className={styles.resultLabel}>Then follow the path</p>
                      <h3 className={styles.resultPath}>{result.path.title}</h3>
                      <p>{result.path.tagline}</p>
                      {interest === 'it-fundamentals' && (
                        <p>Our IT Fundamentals courses are coming soon. Networking is the closest place to start today.</p>
                      )}
                      <ButtonLink to={`/paths/${result.path.slug}`} variant="secondary" iconEnd={<ArrowRight aria-hidden="true" />}>
                        View this learning path
                      </ButtonLink>
                    </>
                  ) : (
                    <>
                      <p className={styles.resultLabel}>Still deciding?</p>
                      <h3 className={styles.resultPath}>Start with the fundamentals</h3>
                      <p>
                        This course shows how computers connect and share work, which makes every other area easier to choose and learn.
                      </p>
                      <ButtonLink to="/paths" variant="secondary" iconEnd={<ArrowRight aria-hidden="true" />}>
                        Compare learning paths
                      </ButtonLink>
                    </>
                  )}
                  <p className={styles.small}>
                    Prefer to browse? <Link to="/courses">See every course</Link>.
                  </p>
                </div>
              </div>
            </>
          ) : (
            <p id="result-title" className={styles.waiting}>
              {interest ? 'One more question and your suggestion will appear here.' : 'Choose an answer for each question to see your suggested first course.'}
            </p>
          )}
        </section>
      </div>
    </>
  );
}
