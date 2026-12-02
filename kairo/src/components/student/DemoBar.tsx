import { useNavigate } from 'react-router';
import { FlaskConical } from 'lucide-react';
import { useDemoSession } from '@/hooks/useStudent';
import { studentStore } from '@/services/studentStore';
import styles from './DemoBar.module.css';

/** Makes it unmistakable that this is a demo and not a real account. */
export function DemoBar() {
  const { active, saved } = useDemoSession();
  const navigate = useNavigate();
  if (!active) return null;

  return (
    <div className={styles.bar} role="region" aria-label="Demo notice">
      <p>
        <FlaskConical aria-hidden="true" />
        <span>
          <strong>Demo learning environment.</strong>{' '}
          {saved
            ? 'Not a real account: progress is saved only in this browser.'
            : 'This browser is blocking storage, so progress will be lost when you close this page.'}
        </span>
      </p>
      <button
        type="button"
        onClick={async () => {
          // Leave first, so the closed demo does not flash its "enter the demo" screen.
          await navigate('/');
          studentStore.exit();
        }}
      >
        Exit demo
      </button>
    </div>
  );
}
