import { useState, type FormEvent } from 'react';
import { Link } from 'react-router';
import { Info } from 'lucide-react';
import { Logo } from '@/components/brand/Logo';
import { Button } from '@/components/ui/Button';
import { useDocumentTitle } from '@/hooks/useDocumentTitle';
import styles from './SignInPage.module.css';

/**
 * Sign-in UI only. Accounts arrive in Phase 3; until then the form validates
 * locally and states plainly that nothing is sent or stored.
 */
export function SignInPage() {
  useDocumentTitle('Sign In');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [errors, setErrors] = useState<{ email?: string; password?: string }>({});
  const [submitted, setSubmitted] = useState(false);

  const onSubmit = (event: FormEvent) => {
    event.preventDefault();
    const next: typeof errors = {};
    if (!email.trim()) next.email = 'Enter your email address.';
    else if (!/^\S+@\S+\.\S+$/.test(email)) next.email = 'Enter an email address like name@example.com.';
    if (!password) next.password = 'Enter your password.';
    setErrors(next);
    setSubmitted(Object.keys(next).length === 0);
    if (next.email) document.getElementById('email')?.focus();
    else if (next.password) document.getElementById('password')?.focus();
  };

  return (
    <div className={`container ${styles.wrap}`}>
      <div className={styles.card}>
        <Logo withTagline size="md" />
        <h1 className={styles.title}>Welcome back</h1>

        <p className={styles.notice}>
          <Info aria-hidden="true" />
          <span>
            Student accounts aren’t live yet. This is a preview of the sign-in screen: nothing you enter is sent or stored.
          </span>
        </p>

        <form className={styles.form} onSubmit={onSubmit} noValidate>
          <div className={styles.field}>
            <label htmlFor="email">Email address</label>
            <input
              id="email"
              type="email"
              autoComplete="email"
              value={email}
              onChange={(e) => setEmail(e.target.value)}
              aria-invalid={!!errors.email}
              aria-describedby={errors.email ? 'email-error' : undefined}
            />
            {errors.email && <p id="email-error" className={styles.error}>{errors.email}</p>}
          </div>
          <div className={styles.field}>
            <label htmlFor="password">Password</label>
            <input
              id="password"
              type="password"
              autoComplete="current-password"
              value={password}
              onChange={(e) => setPassword(e.target.value)}
              aria-invalid={!!errors.password}
              aria-describedby={errors.password ? 'password-error' : undefined}
            />
            {errors.password && <p id="password-error" className={styles.error}>{errors.password}</p>}
          </div>
          <Button type="submit" block size="lg">Sign In</Button>
          <div role="status" aria-live="polite">
            {submitted && (
              <p className={styles.status}>
                Sign-in isn’t available yet. When accounts launch, you’ll be able to sign in here to track your progress.
              </p>
            )}
          </div>
        </form>

        <p className={styles.footer}>
          New to KAIRO? <Link to="/get-started">Find your first course</Link> or <Link to="/demo">try the student demo</Link>
        </p>
      </div>
    </div>
  );
}
