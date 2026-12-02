import { useEffect, useRef, useState, type KeyboardEvent } from 'react';
import { CircleCheck, CircleX, Lightbulb, ListChecks, Play, RotateCcw, ShieldCheck } from 'lucide-react';
import { Button } from '@/components/ui/Button';
import { Dialog } from '@/components/ui/Dialog';
import { getRunner, type RunResult } from '@/services/exerciseRunner';
import type { ExerciseDefinition, ExerciseLanguage, ExerciseRecord } from '@/types/learning';
import { RichText } from './RichText';
import styles from './CodeExercise.module.css';

const languageLabel: Record<ExerciseLanguage, string> = { html: 'HTML', css: 'CSS', javascript: 'JavaScript' };
const ATTEMPTS_BEFORE_SOLUTION = 3;
const SAVE_DELAY_MS = 600;

interface CodeExerciseProps {
  exercise: ExerciseDefinition;
  record?: ExerciseRecord;
  onCheck: (code: string[], passed: boolean) => void;
  onSave: (code: string[] | undefined) => void;
}

/** Coding exercise: instructions, editor, live result, requirement checks, hints and reset. */
export function CodeExercise({ exercise, record, onCheck, onSave }: CodeExerciseProps) {
  const starter = exercise.files.map((f) => f.starter);
  const [code, setCode] = useState<string[]>(() => (record?.code?.length === starter.length ? record.code : starter));
  const [active, setActive] = useState(() => Math.max(0, exercise.files.findIndex((f) => !f.readOnly && f.language === exercise.language)));
  const [result, setResult] = useState<RunResult | null>(null);
  const [checked, setChecked] = useState(false);
  const [running, setRunning] = useState(false);
  const [hintsShown, setHintsShown] = useState(0);
  const [confirmingReset, setConfirmingReset] = useState(false);

  const hostRef = useRef<HTMLDivElement>(null);
  const saveTimer = useRef<number | undefined>(undefined);
  const pendingSave = useRef<string[] | null>(null);
  const onSaveRef = useRef(onSave);
  useEffect(() => {
    onSaveRef.current = onSave;
  });

  // Save what was typed even if the student leaves before the delay has passed.
  useEffect(
    () => () => {
      window.clearTimeout(saveTimer.current);
      if (pendingSave.current) onSaveRef.current(pendingSave.current);
    },
    [],
  );

  const runner = getRunner(exercise.language);
  const isScript = exercise.language === 'javascript';
  const file = exercise.files[active];
  const passed = checked && result !== null && !result.error && result.passed.every(Boolean);

  const edit = (value: string) => {
    const next = code.map((c, i) => (i === active ? value : c));
    setCode(next);
    setChecked(false);
    pendingSave.current = next;
    window.clearTimeout(saveTimer.current);
    saveTimer.current = window.setTimeout(() => {
      onSaveRef.current(next);
      pendingSave.current = null;
    }, SAVE_DELAY_MS);
  };

  const cancelPendingSave = () => {
    window.clearTimeout(saveTimer.current);
    pendingSave.current = null;
  };

  const run = async (check: boolean) => {
    if (!hostRef.current || running) return;
    setRunning(true);
    const outcome = await runner.run(exercise, code, hostRef.current);
    setRunning(false);
    setResult(outcome);
    setChecked(check);
    if (check) {
      cancelPendingSave();
      onCheck(code, !outcome.error && outcome.passed.every(Boolean));
    }
  };

  const reset = () => {
    cancelPendingSave();
    setCode(starter);
    setResult(null);
    setChecked(false);
    setHintsShown(0);
    hostRef.current?.replaceChildren();
    onSave(undefined);
    setConfirmingReset(false);
  };

  const onKeyDown = (event: KeyboardEvent<HTMLTextAreaElement>) => {
    const area = event.currentTarget;
    if (event.key === 'Tab' && !event.shiftKey && area.dataset.leave !== 'true') {
      event.preventDefault();
      area.setRangeText('  ', area.selectionStart, area.selectionEnd, 'end');
      edit(area.value);
    }
    // Escape, then Tab, moves on: the editor never traps keyboard users.
    area.dataset.leave = String(event.key === 'Escape');
  };

  const lineCount = code[active].split('\n').length;
  const showSolution = (record?.attempts ?? 0) >= ATTEMPTS_BEFORE_SOLUTION || Boolean(record?.passedAt);

  return (
    <section className={styles.exercise} aria-labelledby="exercise-title">
      <div className={styles.brief}>
        <div className={styles.briefHead}>
          <h2 id="exercise-title" className={styles.title}>Your turn</h2>
          <span className={styles.language}>{languageLabel[exercise.language]}</span>
        </div>
        <ol className={styles.steps}>
          {exercise.instructions.map((step) => <li key={step}><RichText text={step} /></li>)}
        </ol>
        <p className={styles.expected}><strong>Expected result:</strong> <RichText text={exercise.expected} /></p>
      </div>

      <div className={styles.workspace}>
        <div className={styles.editor}>
          <div className={styles.tabs} role="group" aria-label="Files">
            {exercise.files.map((f, i) => (
              <button key={f.name} type="button" aria-pressed={i === active} className={styles.tab} onClick={() => setActive(i)}>
                {f.name}{f.readOnly ? ' (read only)' : ''}
              </button>
            ))}
          </div>
          <div className={styles.codeArea}>
            <pre className={styles.lines} aria-hidden="true">{Array.from({ length: lineCount }, (_, i) => i + 1).join('\n')}</pre>
            <textarea
              key={file.name}
              className={styles.input}
              value={code[active]}
              readOnly={file.readOnly}
              rows={Math.max(lineCount, 12)}
              onChange={(event) => edit(event.target.value)}
              onKeyDown={file.readOnly ? undefined : onKeyDown}
              aria-label={`${file.name} code editor`}
              aria-describedby="editor-help"
              spellCheck={false}
              autoCapitalize="off"
              autoCorrect="off"
              autoComplete="off"
              wrap="off"
            />
          </div>
          <p id="editor-help" className={styles.help}>Tab indents. Press Escape, then Tab, to leave the editor.</p>
        </div>

        <div className={styles.output}>
          <p className={styles.outputLabel}>{isScript ? 'Console' : 'Preview'}</p>
          {isScript && (
            <pre className={styles.console} tabIndex={0} aria-label="Console output">
              {result ? result.logs.join('\n') || (result.error ? '' : 'Your code ran, but printed nothing.') : 'Run your code to see its output.'}
            </pre>
          )}
          {!isScript && !result && <p className={styles.placeholder}>Run your code to see the page.</p>}
          <div ref={hostRef} className={isScript ? styles.hiddenHost : styles.host} />
        </div>
      </div>

      <div className={styles.actions}>
        <Button variant="secondary" size="sm" iconStart={<Play aria-hidden="true" />} onClick={() => run(false)} disabled={running}>Run</Button>
        <Button size="sm" iconStart={<ListChecks aria-hidden="true" />} onClick={() => run(true)} disabled={running}>Check answer</Button>
        {hintsShown < exercise.hints.length && (
          <Button variant="ghost" size="sm" iconStart={<Lightbulb aria-hidden="true" />} onClick={() => setHintsShown(hintsShown + 1)}>
            {hintsShown === 0 ? 'Show a hint' : 'Another hint'}
          </Button>
        )}
        <Button variant="ghost" size="sm" iconStart={<RotateCcw aria-hidden="true" />} onClick={() => setConfirmingReset(true)}>Reset</Button>
      </div>

      <div aria-live="polite" className={styles.feedback}>
        {result?.error && (
          <p className={styles.error}><CircleX aria-hidden="true" /> <span><strong>Your code stopped.</strong> {result.error}</span></p>
        )}
        {passed && (
          <p className={styles.success}><CircleCheck aria-hidden="true" /> <span><strong>Correct.</strong> Every requirement is met.</span></p>
        )}
        {checked && result && !passed && !result.error && (
          <p className={styles.partial}>
            <CircleX aria-hidden="true" />
            <span><strong>Not yet.</strong> {result.passed.filter(Boolean).length} of {result.passed.length} requirements met. Look at the ones below and try again.</span>
          </p>
        )}
        {hintsShown > 0 && (
          <ul className={styles.hints} aria-label="Hints">
            {exercise.hints.slice(0, hintsShown).map((hint) => (
              <li key={hint}><Lightbulb aria-hidden="true" /> <span><RichText text={hint} /></span></li>
            ))}
          </ul>
        )}
      </div>

      <div className={styles.requirements}>
        <h3>Requirements</h3>
        <ul>
          {exercise.requirements.map((requirement, i) => {
            const state = !checked || !result ? 'pending' : result.passed[i] && !result.error ? 'met' : 'unmet';
            return (
              <li key={requirement.label} className={styles[state]}>
                {state === 'met' ? <CircleCheck aria-label="Met" /> : state === 'unmet' ? <CircleX aria-label="Not met" /> : <span className={styles.dot} aria-hidden="true" />}
                <span><RichText text={requirement.label} /></span>
              </li>
            );
          })}
        </ul>
      </div>

      {showSolution && (
        <details className={styles.solution}>
          <summary>Compare with one possible solution</summary>
          {exercise.files.filter((f) => !f.readOnly).map((f) => (
            <div key={f.name}>
              <p className={styles.solutionName}>{f.name}</p>
              <pre tabIndex={0}><code>{f.solution.trim()}</code></pre>
            </div>
          ))}
        </details>
      )}

      <p className={styles.sandbox}><ShieldCheck aria-hidden="true" /> {runner.description}</p>

      <Dialog
        open={confirmingReset}
        onClose={() => setConfirmingReset(false)}
        title="Reset this exercise?"
        footer={
          <>
            <Button variant="secondary" onClick={() => setConfirmingReset(false)}>Keep my code</Button>
            <Button onClick={reset}>Reset exercise</Button>
          </>
        }
      >
        <p>Your code will be replaced with the starter code. If you have already passed, your progress is kept.</p>
      </Dialog>
    </section>
  );
}
