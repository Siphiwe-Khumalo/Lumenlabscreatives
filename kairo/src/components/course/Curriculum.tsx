import { useId, useState } from 'react';
import { Link } from 'react-router';
import { BookOpenText, ChevronDown, CircleCheck, CircleHelp, Hammer, PlayCircle, SquareTerminal, type LucideIcon } from 'lucide-react';
import { formatDuration, lessonTypeLabel, pluralise } from '@/lib/format';
import { isLessonComplete, lessonKey } from '@/lib/progress';
import type { CurriculumModule, LessonType } from '@/types/catalog';
import type { StudentState } from '@/types/learning';
import styles from './Curriculum.module.css';

const lessonIcons: Record<LessonType, LucideIcon> = {
  video: PlayCircle,
  reading: BookOpenText,
  exercise: SquareTerminal,
  quiz: CircleHelp,
  project: Hammer,
};

/** Accordion of modules. First module open by default; buttons follow the disclosure pattern. */
export function Curriculum({ modules, learner }: { modules: CurriculumModule[]; learner?: { courseSlug: string; student: StudentState } }) {
  const [open, setOpen] = useState<boolean[]>(() => modules.map((_, i) => i === 0));
  const allOpen = open.every(Boolean);
  const baseId = useId();

  return (
    <div className={styles.curriculum}>
      <div className={styles.toolbar}>
        <p className={styles.summary}>
          {pluralise(modules.length, 'module')} · {pluralise(modules.reduce((n, m) => n + m.lessons.length, 0), 'lesson')}
        </p>
        <button type="button" className={styles.toggleAll} onClick={() => setOpen(modules.map(() => !allOpen))}>
          {allOpen ? 'Collapse all' : 'Expand all'}
        </button>
      </div>

      <ol className={styles.modules}>
        {modules.map((mod, index) => {
          const isOpen = open[index];
          const panelId = `${baseId}-panel-${index}`;
          const minutes = mod.lessons.reduce((s, l) => s + l.minutes, 0);
          return (
            <li key={mod.title} className={`${styles.module} ${isOpen ? styles.isOpen : ''}`}>
              <h3 className={styles.moduleHeading}>
                <button
                  type="button"
                  className={styles.moduleButton}
                  aria-expanded={isOpen}
                  aria-controls={panelId}
                  onClick={() => setOpen((prev) => prev.map((v, i) => (i === index ? !v : v)))}
                >
                  <span className={styles.moduleNo} aria-hidden="true">{String(index + 1).padStart(2, '0')}</span>
                  <span className={styles.moduleText}>
                    <span className={styles.moduleTitle}>
                      <span className="visually-hidden">Module {index + 1}: </span>
                      {mod.title}
                    </span>
                    <span className={styles.moduleMeta}>
                      {pluralise(mod.lessons.length, 'lesson')} · {formatDuration(minutes)}
                    </span>
                  </span>
                  <ChevronDown className={styles.chevron} aria-hidden="true" />
                </button>
              </h3>
              <div id={panelId} className={styles.panel} hidden={!isOpen}>
                <p className={styles.moduleSummary}>{mod.summary}</p>
                <ul className={styles.lessons}>
                  {mod.lessons.map((lesson) => {
                    const id = learner && 'id' in lesson ? String(lesson.id) : null;
                    const complete = learner && id ? isLessonComplete(learner.student, learner.courseSlug, id) : false;
                    const Icon = complete ? CircleCheck : lessonIcons[lesson.type];
                    return (
                      <li key={lesson.title} className={styles.lesson}>
                        <Icon className={`${styles.lessonIcon} ${complete ? styles.complete : (styles[lesson.type] ?? '')}`} aria-hidden="true" />
                        <span className={styles.lessonTitle}>
                          {learner && id ? <Link to={`/learn/${lessonKey(learner.courseSlug, id)}`}>{lesson.title}</Link> : lesson.title}
                          {complete && <span className="visually-hidden"> (completed)</span>}
                        </span>
                        <span className={styles.lessonType}>{lessonTypeLabel[lesson.type]}</span>
                        <span className={styles.lessonMin}>{lesson.minutes} min</span>
                      </li>
                    );
                  })}
                </ul>
              </div>
            </li>
          );
        })}
      </ol>
    </div>
  );
}
