import type { Metadata } from 'next';
import localFont from 'next/font/local';
import './globals.css';

const pretendard = localFont({
  src: '../../node_modules/pretendard/dist/web/variable/woff2/PretendardVariable.woff2',
  display: 'swap',
});

export const metadata: Metadata = {
  referrer: 'no-referrer',
  icons: { icon: '/mark.svg' },
  title: 'Gains & Guide | 운동과 식단 기록',
  description: '운동과 식사를 기록하고 하루 영양과 소모 열량을 확인하세요.',
  robots: { index: false, follow: false },
};

export default function Layout({ children }: { children: React.ReactNode }) {
  return <html lang="ko"><body className={pretendard.className}>{children}</body></html>;
}
