import type { Metadata } from 'next';
import localFont from 'next/font/local';
import './globals.css';

const pretendard = localFont({
  src: '../../node_modules/pretendard/dist/web/variable/woff2/PretendardVariable.woff2',
  display: 'swap',
});

export const metadata: Metadata = {
  title: 'Gains & Guide | 운동 기록',
  description: '운동과 세트를 기록하고 오늘의 운동량을 확인하세요.',
  robots: { index: false, follow: false },
};

export default function Layout({ children }: { children: React.ReactNode }) {
  return <html lang="ko"><body className={pretendard.className}>{children}</body></html>;
}
