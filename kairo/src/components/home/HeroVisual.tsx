import { Check, CircleCheck, Play } from 'lucide-react';
import styles from './HeroVisual.module.css';

/**
 * Illustrative preview of a KAIRO lesson: instructions, an editor and
 * instant feedback. Purely decorative UI, so it is exposed to assistive
 * technology as a single labelled image.
 */
export function HeroVisual() {
  return (
    <div
      className={styles.stage}
      role="img"
      aria-label="Illustration of a KAIRO lesson: a short instruction, a code editor with a JavaScript function, and a message confirming the answer is correct."
    >
      <div className={styles.backdrop} />

      <div className={styles.window}>
        <div className={styles.windowBar}>
          <span className={styles.dots}><i /><i /><i /></span>
          <span className={styles.windowTitle}>Lesson 4 · Your first function</span>
        </div>

        <div className={styles.task}>
          <span className={styles.taskLabel}>Your task</span>
          <p>Write a function that greets a learner by name, then call it.</p>
        </div>

        <pre className={styles.code}>
          <code>
            <span className={styles.ln}>1</span><span className={styles.kw}>function</span> <span className={styles.fn}>greet</span>(name) {'{'}{'\n'}
            <span className={styles.ln}>2</span>{'  '}<span className={styles.kw}>return</span> <span className={styles.str}>`Hello, ${'{'}name{'}'}!`</span>;{'\n'}
            <span className={styles.ln}>3</span>{'}'}{'\n'}
            <span className={styles.ln}>4</span>{'\n'}
            <span className={styles.ln}>5</span><span className={styles.fn}>greet</span>(<span className={styles.str}>"KAIRO"</span>);<span className={styles.caret} />
          </code>
        </pre>

        <div className={styles.result}>
          <span className={styles.run}><Play aria-hidden="true" /> Run</span>
          <span className={styles.output}>
            <CircleCheck aria-hidden="true" />
            <span><strong>Hello, KAIRO!</strong> That’s correct.</span>
          </span>
        </div>
      </div>

      <div className={`${styles.float} ${styles.progress}`}>
        <span className={styles.floatLabel}>Module 2 · Building blocks</span>
        <ul>
          <li className={styles.done}><Check aria-hidden="true" /> Making decisions</li>
          <li className={styles.done}><Check aria-hidden="true" /> Your first function</li>
          <li><span className={styles.todo} /> Quiz: programming basics</li>
        </ul>
        <span className={styles.bar}><span style={{ width: '66%' }} /></span>
      </div>

      <div className={`${styles.float} ${styles.loop}`}>
        <code>learn();</code>
        <code>build();</code>
        <code className={styles.loopActive}>repeat();</code>
      </div>
    </div>
  );
}
