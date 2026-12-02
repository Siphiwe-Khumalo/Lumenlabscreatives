import { useState } from 'react';
import { Link, useNavigate, useSearchParams } from 'react-router';
import { ArrowRight, FlaskConical, Sprout, UserRound } from 'lucide-react';
import { PageHeader } from '@/components/layout/PageHeader';
import { Button } from '@/components/ui/Button';
import { Dialog } from '@/components/ui/Dialog';
import { useDemoSession } from '@/hooks/useStudent';
import { useDocumentTitle } from '@/hooks/useDocumentTitle';
import { studentStore } from '@/services/studentStore';
import styles from './DemoPage.module.css';

type Choice = 'sample' | 'fresh';

/** Entry to the demo learning environment. There is no sign-in here, real or simulated. */
export function DemoPage() {
  useDocumentTitle('Student demo');
  const { student } = useDemoSession();
  const navigate = useNavigate();
  const [params] = useSearchParams();
  const [replacing, setReplacing] = useState<Choice | null>(null);

  // Only ever continue to a page inside KAIRO.
  const next = params.get('next') ?? '';
  const destination = /^\/(?![/\\])/.test(next) ? next : '/dashboard';

  const start = (choice: Choice) => {
    if (choice === 'sample') studentStore.startSample();
    else studentStore.startFresh();
    navigate(destination);
  };
  const choose = (choice: Choice) => (student ? setReplacing(choice) : start(choice));

  return (
    <>
      <PageHeader
        eyebrow="// student demo"
        title="Step into the KAIRO learning environment"
        description="Try the full student experience: lessons, coding exercises, quizzes, progress and certificates."
      />
      <div className={`container ${styles.wrap}`}>
        <p className={styles.notice}>
          <FlaskConical aria-hidden="true" />
          <span>
            <strong>This is a demo, not an account.</strong> There is no registration or password. Progress is saved only
            in this browser, and the sample student is fictional. Student accounts are planned for a later release.
          </span>
        </p>

        {student && (
          <section className={styles.resume} aria-labelledby="resume-title">
            <div>
              <h2 id="resume-title" className={styles.title}>Continue as {student.profile.name}</h2>
              <p>Your demo progress is still saved in this browser.</p>
            </div>
            <Button
              iconEnd={<ArrowRight aria-hidden="true" />}
              onClick={() => {
                studentStore.resume();
                navigate(destination);
              }}
            >
              Continue demo
            </Button>
          </section>
        )}

        <ul className={styles.choices}>
          <li className={styles.choice}>
            <span className={styles.icon}><UserRound aria-hidden="true" /></span>
            <h2 className={styles.title}>Explore with sample progress</h2>
            <p>Enter as Naledi Dlamini, a fictional student who has finished one course and is working through two more.</p>
            <Button variant={student ? 'secondary' : 'primary'} onClick={() => choose('sample')}>Use the sample student</Button>
          </li>
          <li className={styles.choice}>
            <span className={styles.icon}><Sprout aria-hidden="true" /></span>
            <h2 className={styles.title}>Start from the beginning</h2>
            <p>Begin with no courses and no progress, exactly as a new student would.</p>
            <Button variant="secondary" onClick={() => choose('fresh')}>Start fresh</Button>
          </li>
        </ul>
        <p className={styles.small}>Just browsing? <Link to="/courses">Explore the course catalogue</Link> without the demo.</p>
      </div>

      <Dialog
        open={replacing !== null}
        onClose={() => setReplacing(null)}
        title="Replace your demo progress?"
        footer={
          <>
            <Button variant="secondary" onClick={() => setReplacing(null)}>Keep my progress</Button>
            <Button onClick={() => replacing && start(replacing)}>Replace it</Button>
          </>
        }
      >
        <p>Starting again permanently removes the demo progress, code and certificates saved in this browser.</p>
      </Dialog>
    </>
  );
}
