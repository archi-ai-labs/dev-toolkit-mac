// jsdom ships no types, and @types/jsdom is not installed. build/csp.test.ts needs only the parser
// result, so this declares that much. tsconfig.node.json has no DOM lib, hence the plain shapes.
declare module 'jsdom' {
  interface ParsedElement {
    readonly textContent: string | null;
    getAttribute(name: string): string | null;
  }
  interface ParsedDocument {
    querySelector(selectors: string): ParsedElement | null;
    querySelectorAll(selectors: string): Iterable<ParsedElement>;
  }
  export class JSDOM {
    constructor(html?: string);
    readonly window: { readonly document: ParsedDocument };
  }
}
