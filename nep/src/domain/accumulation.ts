// Illustrative only: shown in the "cham" About card, never applied to user data.
export function compound(rate: number, days: number): number {
  return (1 + rate) ** days;
}
