import { useState } from 'react';
import * as Dialog from '@radix-ui/react-dialog';
import { Search, X } from 'lucide-react';
import { useQuery } from '@tanstack/react-query';
import { type Exercise, search } from '@/lib/workout';
import { Button } from '@/components/ui/button';

export function Picker({ replace, select, close }: {
  replace: boolean;
  select: (exercise: Exercise) => void;
  close: () => void;
}) {
  const [query, setQuery] = useState('');
  const catalog = useQuery({
    queryKey: ['public-exercises'],
    staleTime: Infinity,
    retry: 1,
    queryFn: async ({ signal }): Promise<Exercise[]> => {
      const response = await fetch('/generated/exercises.json', { signal });
      if (!response.ok) throw new Error('Catalog unavailable');
      return response.json();
    },
  });
  const results = search(catalog.data ?? [], query);

  return (
    <Dialog.Root open onOpenChange={open => { if (!open) close(); }}>
      <Dialog.Portal>
        <Dialog.Overlay className="fixed inset-0 z-10 bg-[#072424]/50" />
        <Dialog.Content aria-describedby={undefined} className="picker">
          <div className="flex items-center justify-between">
            <Dialog.Title asChild><h2>{replace ? '운동 변경' : '운동 추가'}</h2></Dialog.Title>
            <Dialog.Close aria-label="닫기" className="p-2"><X /></Dialog.Close>
          </div>
          <label className="my-4 flex items-center gap-3 rounded-xl border border-line px-4 focus-within:border-primary">
            <Search size={20} className="text-muted" />
            <input className="h-12 w-full outline-none" aria-label="운동 검색" placeholder="운동 이름 검색" value={query}
              onChange={event => setQuery(event.target.value)} />
          </label>
          <div className="overflow-auto">
            {catalog.isPending ? '운동을 불러오는 중…' : catalog.isError ?
              <Button onClick={() => catalog.refetch()}>다시 시도</Button> :
              !results.length ? '일치하는 운동이 없습니다.' :
              results.map(exercise => (
                <button type="button" key={exercise.id} onClick={() => select(exercise)}
                  className="block w-full rounded-lg px-2 py-3 text-left font-semibold hover:bg-mint">
                  {exercise.name}
                  <span className="block text-sm font-normal text-muted">{exercise.id}</span>
                </button>
              ))}
          </div>
        </Dialog.Content>
      </Dialog.Portal>
    </Dialog.Root>
  );
}
