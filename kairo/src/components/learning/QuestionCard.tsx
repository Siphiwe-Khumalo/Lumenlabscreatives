import { useId, useState } from 'react';
import { CircleCheck, CircleX } from 'lucide-react';
import { Button } from '@/components/ui/Button';
import type { QuizQuestion } from '@/types/learning';
import { RichText } from './RichText';
import styles from './QuestionCard.module.css';

interface QuestionCardProps {
  question: QuizQuestion;
  /** Called once, when the answer is submitted. */
  onAnswered?: (correct: boolean) => void;
  /** Allows another attempt after a wrong answer (knowledge checks, not quizzes). */
  allowRetry?: boolean;
}

/**
 * One multiple-choice or true/false question with immediate feedback.
 * Used by both quizzes and the knowledge checks inside lessons.
 */
export function QuestionCard({ question, onAnswered, allowRetry = false }: QuestionCardProps) {
  const name = useId();
  const [selected, setSelected] = useState<number | null>(null);
  const [submitted, setSubmitted] = useState(false);

  const options = question.type === 'true-false' ? ['True', 'False'] : question.options;
  const answer = question.type === 'true-false' ? (question.answer ? 0 : 1) : question.answer;
  const correct = selected === answer;

  return (
    <form
      className={styles.card}
      onSubmit={(event) => {
        event.preventDefault();
        if (selected === null || submitted) return;
        setSubmitted(true);
        onAnswered?.(correct);
      }}
    >
      <fieldset className={styles.fieldset} disabled={submitted}>
        <legend className={styles.prompt}><RichText text={question.prompt} /></legend>
        <div className={styles.options}>
          {options.map((option, i) => {
            const isRight = submitted && i === answer;
            const isWrong = submitted && i === selected && !isRight;
            return (
              <label key={option} className={`${styles.option} ${isRight ? styles.right : ''} ${isWrong ? styles.wrong : ''}`}>
                <input type="radio" name={name} value={i} checked={selected === i} onChange={() => setSelected(i)} />
                <span className={styles.optionText}><RichText text={option} /></span>
                {isRight && <span className={styles.mark}><CircleCheck aria-hidden="true" /> Correct answer</span>}
                {isWrong && <span className={styles.mark}><CircleX aria-hidden="true" /> Your answer</span>}
              </label>
            );
          })}
        </div>
      </fieldset>

      <div aria-live="polite">
        {submitted && (
          <div className={`${styles.feedback} ${correct ? styles.good : styles.notYet}`}>
            {correct ? <CircleCheck aria-hidden="true" /> : <CircleX aria-hidden="true" />}
            <p>
              <strong>{correct ? 'That’s right.' : 'Not quite.'}</strong> <RichText text={question.explanation} />
            </p>
          </div>
        )}
      </div>

      {!submitted && (
        <Button type="submit" size="sm" variant="dark" disabled={selected === null} className={styles.submit}>
          Check answer
        </Button>
      )}
      {submitted && !correct && allowRetry && (
        <Button
          size="sm"
          variant="secondary"
          className={styles.submit}
          onClick={() => {
            setSubmitted(false);
            setSelected(null);
          }}
        >
          Try again
        </Button>
      )}
    </form>
  );
}
