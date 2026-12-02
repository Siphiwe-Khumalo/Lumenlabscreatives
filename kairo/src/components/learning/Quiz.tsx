import { useEffect, useRef, useState } from 'react';
import { CircleCheck, CircleX, RotateCcw, Trophy } from 'lucide-react';
import { Button } from '@/components/ui/Button';
import { isPass, QUIZ_PASS_RATIO } from '@/lib/progress';
import type { QuizDefinition, QuizRecord } from '@/types/learning';
import { QuestionCard } from './QuestionCard';
import { RichText } from './RichText';
import styles from './Quiz.module.css';

interface QuizProps {
  quiz: QuizDefinition;
  record?: QuizRecord;
  onComplete: (score: number, total: number) => void;
}

/** Reusable quiz: one question at a time, then a score and a chance to retry. */
export function Quiz({ quiz, record, onComplete }: QuizProps) {
  const total = quiz.questions.length;
  const [attempt, setAttempt] = useState(0);
  const [started, setStarted] = useState(false);
  const [index, setIndex] = useState(0);
  const [answers, setAnswers] = useState<boolean[]>([]);
  const headingRef = useRef<HTMLHeadingElement>(null);

  const finished = index === total;
  const score = answers.filter(Boolean).length;

  // Move focus to the new question or result so keyboard users do not lose their place.
  useEffect(() => {
    if (started) headingRef.current?.focus();
  }, [started, index, attempt]);

  const restart = () => {
    setAnswers([]);
    setIndex(0);
    setAttempt((n) => n + 1);
    setStarted(true);
  };

  if (!started) {
    return (
      <section className={styles.quiz} aria-labelledby="quiz-title">
        <h2 id="quiz-title" className={styles.title}>{record ? 'Ready for another go?' : 'Check what you understand'}</h2>
        <p>
          {total} questions, with feedback after each one. You need {Math.round(QUIZ_PASS_RATIO * 100)}% to pass, and you
          can retry as often as you like.
        </p>
        {record && (
          <p className={styles.best}>
            {record.passedAt && <CircleCheck aria-hidden="true" />}
            Best score: <strong>{record.bestScore} of {record.total}</strong>
            {record.passedAt ? ' (passed)' : ''}
          </p>
        )}
        <Button onClick={restart} className={styles.action}>{record ? 'Retry quiz' : 'Start quiz'}</Button>
      </section>
    );
  }

  if (finished) {
    const passed = isPass(score, total);
    return (
      <section className={styles.quiz} aria-labelledby="quiz-title">
        <span className={`${styles.icon} ${passed ? styles.iconPass : ''}`}>
          {passed ? <Trophy aria-hidden="true" /> : <RotateCcw aria-hidden="true" />}
        </span>
        <h2 id="quiz-title" ref={headingRef} tabIndex={-1} className={styles.title}>{passed ? 'Quiz passed' : 'Almost there'}</h2>
        <p className={styles.score}>
          You scored <strong>{score} of {total}</strong> ({Math.round((score / total) * 100)}%).
        </p>
        <p>
          {!passed
            ? 'Review the lessons if you need to, then try again. Your best score is kept.'
            : score === total
              ? 'Every answer was correct. Excellent work.'
              : 'Well done. Look over anything you missed before moving on.'}
        </p>
        <ol className={styles.review} aria-label="Your answers">
          {quiz.questions.map((question, i) => (
            <li key={question.id} className={answers[i] ? styles.ok : styles.miss}>
              {answers[i] ? <CircleCheck aria-label="Correct" /> : <CircleX aria-label="Incorrect" />}
              <span><RichText text={question.prompt} /></span>
            </li>
          ))}
        </ol>
        <Button
          variant={passed ? 'secondary' : 'primary'}
          iconStart={<RotateCcw aria-hidden="true" />}
          onClick={restart}
          className={styles.action}
        >
          Retry quiz
        </Button>
      </section>
    );
  }

  const question = quiz.questions[index];
  const answered = answers.length > index;
  return (
    <section className={styles.quiz} aria-labelledby="quiz-title">
      <h2 id="quiz-title" ref={headingRef} tabIndex={-1} className={styles.count}>Question {index + 1} of {total}</h2>
      <QuestionCard
        key={`${attempt}-${question.id}`}
        question={question}
        onAnswered={(correct) => setAnswers((previous) => [...previous, correct])}
      />
      {answered && (
        <Button
          className={styles.action}
          onClick={() => {
            if (index + 1 === total) onComplete(score, total);
            setIndex(index + 1);
          }}
        >
          {index + 1 === total ? 'See my score' : 'Next question'}
        </Button>
      )}
    </section>
  );
}
