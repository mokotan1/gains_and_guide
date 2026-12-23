import type { ComponentProps } from 'react';
import { cva, type VariantProps } from 'class-variance-authority';
import { cn } from '@/lib/utils';

const variants = cva(
  'inline-flex items-center justify-center gap-2 rounded-xl font-semibold transition-colors disabled:cursor-not-allowed disabled:opacity-50 [&_svg]:size-5',
  {
    variants: {
      variant: {
        default: 'bg-primary text-white hover:bg-[#0d5145]',
        accent: 'bg-accent text-[#182e30] hover:bg-[#ffbc98]',
        outline: 'border border-line bg-white hover:bg-mint',
        ghost: 'text-muted hover:bg-mint hover:text-primary',
      },
      size: {
        default: 'min-h-11 px-5',
        icon: 'size-10',
      },
    },
    defaultVariants: { variant: 'default', size: 'default' },
  },
);

type ButtonProps = ComponentProps<'button'> & VariantProps<typeof variants>;
export function Button({ className, variant, size, type = 'button', ...props }: ButtonProps) {
  return <button type={type} className={cn(variants({ variant, size }), className)} {...props} />;
}
