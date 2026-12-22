import { vi } from '../../copy/vi';
import { useAppStore } from '../../store/appStore';
import { Button } from '../../ui/Button';
import { Icon } from '../../ui/Icon';
import { useAskBuddy } from './add';

/** "Thêm với buddy" in the header. Not on an empty day, whose middle has the same as its main button. */
export function AddWithBuddy({ className }: { className?: string }) {
  const ask = useAskBuddy();
  const any = useAppStore((s) => Object.values(s.data.habits).some((h) => h.lifecycle !== 'retired'));
  if (!any) return null;
  return (
    <Button variant="secondary" size="sm" className={className} onClick={() => ask(vi.home.askWords)}>
      <Icon name="plus" size={16} />
      <span>{vi.home.addWithBuddy}</span>
    </Button>
  );
}
