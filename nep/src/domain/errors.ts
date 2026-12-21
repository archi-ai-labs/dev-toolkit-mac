export type DomainErrorCode =
  | 'NOT_FOUND'
  | 'ANCHOR_HAS_DEPENDENTS'
  | 'ANCHOR_CYCLE'
  | 'ANCHOR_NOT_ELIGIBLE'
  | 'DATE_NOT_LOGGABLE'
  | 'DRAFT_INCOMPLETE'
  | 'INVALID_INPUT'
  | 'PLAN_NOT_ELIGIBLE'
  | 'PLAN_INCOMPLETE'
  | 'PLAN_NOT_ACTIVE'
  | 'SCHEMA_NEWER';

// Explicit fields: constructor parameter properties are not erasable syntax.
export class DomainError extends Error {
  readonly code: DomainErrorCode;
  readonly detail?: unknown;
  constructor(code: DomainErrorCode, detail?: unknown) {
    super(code);
    this.name = 'DomainError';
    this.code = code;
    this.detail = detail;
  }
}

export const isDomainError = (e: unknown, code?: DomainErrorCode): e is DomainError =>
  e instanceof DomainError && (code === undefined || e.code === code);

/** Marks a function whose body has not been written yet. Must not remain after the build. */
export function pending(name: string): never {
  throw new Error(`not implemented: ${name}`);
}
