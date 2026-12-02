import { useState, type FormEvent } from 'react';
import { useNavigate } from 'react-router';
import { Info } from 'lucide-react';
import { PageHeader } from '@/components/layout/PageHeader';
import { Button } from '@/components/ui/Button';
import { Dialog } from '@/components/ui/Dialog';
import { useStudent } from '@/hooks/useStudent';
import { useDocumentTitle } from '@/hooks/useDocumentTitle';
import { formatDate, pluralise } from '@/lib/format';
import { enrolledCourses, overallProgress } from '@/lib/progress';
import { studentStore } from '@/services/studentStore';
import styles from './ProfilePage.module.css';

const MAX_NAME = 60;

export function ProfilePage() {
  useDocumentTitle('Profile');
  const student = useStudent();
  const navigate = useNavigate();
  const overall = overallProgress(student);
  const [name, setName] = useState(student.profile.name);
  const [error, setError] = useState('');
  const [saved, setSaved] = useState(false);
  const [confirming, setConfirming] = useState(false);

  const onSubmit = (event: FormEvent) => {
    event.preventDefault();
    const clean = name.trim().replace(/\s+/g, ' ');
    setSaved(false);
    if (!clean) {
      setError('Enter a name.');
      document.getElementById('display-name')?.focus();
      return;
    }
    setError('');
    setName(clean);
    studentStore.rename(clean);
    setSaved(true);
  };

  return (
    <>
      <PageHeader eyebrow="// profile" title="Profile" description="Your demo student details and learning summary." />
      <div className={`container ${styles.body}`}>
        <section className={styles.card} aria-labelledby="details-title">
          <h2 id="details-title" className={styles.heading}>Student details</h2>
          <form className={styles.form} onSubmit={onSubmit} noValidate>
            <label htmlFor="display-name">Display name</label>
            <input
              id="display-name"
              value={name}
              maxLength={MAX_NAME}
              autoComplete="off"
              aria-invalid={!!error}
              aria-describedby={error ? 'name-error' : 'name-help'}
              onChange={(event) => {
                setName(event.target.value);
                setSaved(false);
              }}
            />
            {error ? <p id="name-error" className={styles.error}>{error}</p> : <p id="name-help" className={styles.help}>Used on certificates you earn from now on.</p>}
            <Button type="submit" size="sm" className={styles.start}>Save name</Button>
            <p role="status" className={styles.status}>{saved ? 'Name saved in this browser.' : ''}</p>
          </form>
          <dl className={styles.details}>
            <div><dt>Goal</dt><dd>{student.profile.goal}</dd></div>
            <div><dt>Learning since</dt><dd>{formatDate(student.profile.joinedAt)}</dd></div>
            <div><dt>Courses joined</dt><dd>{enrolledCourses(student).length}</dd></div>
            <div><dt>Lessons completed</dt><dd>{overall.completedLessons}</dd></div>
            <div><dt>Certificates</dt><dd>{pluralise(overall.certificates, 'certificate')}</dd></div>
          </dl>
        </section>

        <section className={styles.card} aria-labelledby="demo-title">
          <h2 id="demo-title" className={styles.heading}>About this demo</h2>
          <p className={styles.notice}>
            <Info aria-hidden="true" />
            <span>This is not a registered account. Everything here is stored only in this browser, and clearing your browser data removes it.</span>
          </p>
          <p>Resetting removes the demo student, all progress, saved code and certificates from this browser.</p>
          <Button variant="secondary" size="sm" className={styles.start} onClick={() => setConfirming(true)}>Reset demo</Button>
        </section>
      </div>

      <Dialog
        open={confirming}
        onClose={() => setConfirming(false)}
        title="Reset the demo?"
        footer={
          <>
            <Button variant="secondary" onClick={() => setConfirming(false)}>Keep my progress</Button>
            <Button
              onClick={async () => {
                await navigate('/demo');
                studentStore.reset();
              }}
            >
              Reset demo
            </Button>
          </>
        }
      >
        <p>This permanently removes all demo progress saved in this browser.</p>
      </Dialog>
    </>
  );
}
