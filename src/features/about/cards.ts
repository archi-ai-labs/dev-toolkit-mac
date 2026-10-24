import { formatCompound } from '../../copy/format';
import { vi } from '../../copy/vi';
import { compound } from '../../domain/accumulation';

// The method cards in list order (SPEC §4 A, §14.4 A). Slugs are part of the routes (#/about/:card)
// and of the contextual "Vì sao?" links, so they never change. vua-suc sits after hai-phut, which it
// continues; nhin-lai closes the list.

export const CARD_SLUGS = [
  'nhin',
  'phieu',
  'gan',
  'hai-phut',
  'vua-suc',
  'don-bay',
  'khong-lo-hai-lan',
  'cham',
  'bot',
  'nhin-lai',
] as const;
export type CardSlug = (typeof CARD_SLUGS)[number];

export const isCardSlug = (slug: string): slug is CardSlug => (CARD_SLUGS as readonly string[]).includes(slug);

/** The tool a card's button opens; cards without one only explain. */
export type CardTool = keyof typeof vi.about.tools;
export const CARD_TOOL: Partial<Record<CardSlug, CardTool>> = {
  nhin: 'editDay',
  phieu: 'identities',
  gan: 'newHabit',
  bot: 'breakPick',
  'nhin-lai': 'review',
};

export function cardTitle(slug: CardSlug): string {
  return vi.about.cards[slug].title;
}

/** The cham card is the only place compounding appears, as an illustration, never on user data. */
export function cardBody(slug: CardSlug): string {
  const body = vi.about.cards[slug].body;
  if (typeof body === 'string') return body;
  return body(formatCompound(compound(0.01, 365)), formatCompound(compound(-0.01, 365)));
}
