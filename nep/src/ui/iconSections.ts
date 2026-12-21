import type { ActivityIcon } from '../domain/activityIcon';

export type IconSection = 'sleep' | 'care' | 'food' | 'move' | 'work' | 'go' | 'chores' | 'fun' | 'mind';

/** The groups of the picker (T1a), in their order. Every icon is in exactly one. */
export const ICON_SECTIONS: readonly { id: IconSection; icons: readonly ActivityIcon[] }[] = [
  { id: 'sleep', icons: ['bed', 'pillow', 'alarm', 'nap', 'lamp', 'eyeMask'] },
  { id: 'care', icons: ['toothbrush', 'shower', 'faceWash', 'razor', 'comb', 'skincare', 'toilet'] },
  { id: 'food', icons: ['coffee', 'tea', 'water', 'riceBowl', 'noodles', 'meal', 'banhMi', 'fruit', 'cook', 'milk'] },
  { id: 'move', icons: ['run', 'walk', 'gym', 'yoga', 'bike', 'swim', 'football', 'badminton', 'pill'] },
  { id: 'work', icons: ['laptop', 'book', 'notebook', 'code', 'meeting', 'call', 'mail', 'briefcase', 'study'] },
  { id: 'go', icons: ['motorbike', 'car', 'bus', 'train', 'home', 'office', 'school'] },
  { id: 'chores', icons: ['broom', 'laundry', 'dishes', 'plant', 'trash', 'market', 'kid', 'pet'] },
  { id: 'fun', icons: ['phone', 'tv', 'game', 'music', 'social', 'camera', 'guitar', 'paint', 'sofa'] },
  { id: 'mind', icons: ['meditate', 'journal', 'breathe', 'family', 'love', 'park', 'sunshine', 'candle'] },
];
