import type { AnchorHTMLAttributes, ButtonHTMLAttributes, ReactNode } from 'react';
import { Link, type LinkProps } from 'react-router';
import styles from './Button.module.css';

type Variant = 'primary' | 'secondary' | 'ghost' | 'dark' | 'light';
type Size = 'sm' | 'md' | 'lg';

interface CommonProps {
  variant?: Variant;
  size?: Size;
  /** Icon placed after the label. */
  iconEnd?: ReactNode;
  /** Icon placed before the label. */
  iconStart?: ReactNode;
  block?: boolean;
  children: ReactNode;
}

function classes(variant: Variant, size: Size, block: boolean | undefined, extra?: string) {
  return [styles.button, styles[variant], styles[size], block ? styles.block : '', extra ?? ''].join(' ');
}

function Inner({ iconStart, iconEnd, children }: Pick<CommonProps, 'iconStart' | 'iconEnd' | 'children'>) {
  return (
    <>
      {iconStart}
      <span>{children}</span>
      {iconEnd}
    </>
  );
}

export function Button({
  variant = 'primary',
  size = 'md',
  block,
  iconEnd,
  iconStart,
  children,
  className,
  type = 'button',
  ...rest
}: CommonProps & ButtonHTMLAttributes<HTMLButtonElement>) {
  return (
    <button type={type} className={classes(variant, size, block, className)} {...rest}>
      <Inner iconStart={iconStart} iconEnd={iconEnd}>{children}</Inner>
    </button>
  );
}

/** Internal navigation styled as a button. */
export function ButtonLink({
  variant = 'primary',
  size = 'md',
  block,
  iconEnd,
  iconStart,
  children,
  className,
  ...rest
}: CommonProps & Omit<LinkProps, 'children'> & Omit<AnchorHTMLAttributes<HTMLAnchorElement>, 'href' | 'children'>) {
  return (
    <Link className={classes(variant, size, block, className)} {...rest}>
      <Inner iconStart={iconStart} iconEnd={iconEnd}>{children}</Inner>
    </Link>
  );
}
