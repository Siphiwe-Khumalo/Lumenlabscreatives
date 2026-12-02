import { Fragment } from 'react';
import { ArrowRight } from 'lucide-react';
import type { Diagram } from '@/types/learning';
import styles from './DiagramView.module.css';

/** Diagrams are HTML, so they reflow on phones and are readable by screen readers. */
export function DiagramView({ diagram, caption }: { diagram: Diagram; caption: string }) {
  return (
    <figure className={styles.figure}>
      <DiagramBody diagram={diagram} />
      <figcaption>{caption}</figcaption>
    </figure>
  );
}

function DiagramBody({ diagram }: { diagram: Diagram }) {
  switch (diagram.type) {
    case 'flow':
      return (
        <ol className={styles.flow}>
          {diagram.steps.map((step, i) => (
            <Fragment key={i}>
              {i > 0 && <li className={styles.arrow} aria-hidden="true"><ArrowRight /></li>}
              <li className={styles.box}>
                <strong>{step.title}</strong>
                {step.text && <span>{step.text}</span>}
              </li>
            </Fragment>
          ))}
        </ol>
      );
    case 'layers':
      return (
        <ol className={styles.layers}>
          {diagram.layers.map((layer) => (
            <li key={layer.title}>
              <strong>{layer.title}</strong>
              {layer.text && <span>{layer.text}</span>}
            </li>
          ))}
        </ol>
      );
    case 'box-model':
      return (
        <div className={styles.boxModel}>
          <div className={styles.margin}>
            <span>margin</span>
            <div className={styles.border}>
              <span>border</span>
              <div className={styles.padding}>
                <span>padding</span>
                <div className={styles.content}>content</div>
              </div>
            </div>
          </div>
        </div>
      );
  }
}
