import { Hammer, KeyRound, Lightbulb, MessageCircleQuestion } from 'lucide-react';
import type { CodeLanguage, LessonBlock } from '@/types/learning';
import { DiagramView } from './DiagramView';
import { QuestionCard } from './QuestionCard';
import { RichText } from './RichText';
import styles from './LessonContent.module.css';

const languageLabel: Record<CodeLanguage, string> = { html: 'HTML', css: 'CSS', javascript: 'JavaScript', text: 'Example' };

/** Renders structured lesson content. */
export function LessonContent({ blocks }: { blocks: LessonBlock[] }) {
  return (
    <div className={styles.content}>
      {blocks.map((block, i) => <Block key={i} block={block} />)}
    </div>
  );
}

function Block({ block }: { block: LessonBlock }) {
  switch (block.kind) {
    case 'heading':
      return <h2 className={styles.heading}>{block.text}</h2>;
    case 'text':
      return <p><RichText text={block.text} /></p>;
    case 'list': {
      const List = block.ordered ? 'ol' : 'ul';
      return (
        <List className={styles.list}>
          {block.items.map((item) => <li key={item}><RichText text={item} /></li>)}
        </List>
      );
    }
    case 'code':
      return (
        <figure className={styles.code}>
          <span className={styles.codeLabel}>{languageLabel[block.language]}</span>
          {/* Focusable so keyboard users can scroll long lines. */}
          <pre tabIndex={0}><code>{block.code}</code></pre>
          {block.caption && <figcaption>{block.caption}</figcaption>}
        </figure>
      );
    case 'note':
      return (
        <aside className={styles.note}>
          <Lightbulb aria-hidden="true" />
          <div>
            <p className={styles.noteTitle}>{block.title}</p>
            <p><RichText text={block.text} /></p>
          </div>
        </aside>
      );
    case 'table':
      return (
        <div className={styles.tableWrap} tabIndex={0} role="group" aria-label={block.caption}>
          <table>
            <caption>{block.caption}</caption>
            <thead>
              <tr>{block.head.map((cell, i) => <th key={i} scope="col"><RichText text={cell} /></th>)}</tr>
            </thead>
            <tbody>
              {block.rows.map((row, r) => (
                <tr key={r}>{row.map((cell, i) => <td key={i}><RichText text={cell} /></td>)}</tr>
              ))}
            </tbody>
          </table>
        </div>
      );
    case 'diagram':
      return <DiagramView diagram={block.diagram} caption={block.caption} />;
    case 'takeaways':
      return (
        <section className={styles.takeaways}>
          <h2 className={styles.boxTitle}><KeyRound aria-hidden="true" /> Key takeaways</h2>
          <ul className={styles.list}>
            {block.items.map((item) => <li key={item}><RichText text={item} /></li>)}
          </ul>
        </section>
      );
    case 'task':
      return (
        <section className={styles.task}>
          <h2 className={styles.boxTitle}><Hammer aria-hidden="true" /> {block.title}</h2>
          <ol className={styles.list}>
            {block.steps.map((step) => <li key={step}><RichText text={step} /></li>)}
          </ol>
        </section>
      );
    case 'check':
      return (
        <section className={styles.check}>
          <h2 className={styles.boxTitle}><MessageCircleQuestion aria-hidden="true" /> Knowledge check</h2>
          <QuestionCard question={block.question} allowRetry />
        </section>
      );
  }
}
