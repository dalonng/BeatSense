Review ONLY the changes introduced in this PR (`git diff origin/${BASE_REF}...HEAD`), using the rest of the repository as read-only context.

Analyze the implementation from a cognitive debt perspective:
- Trace the complete data flow and identify state ownership.
- Identify unnecessary abstractions, forwarding layers, and duplicated state.
- Explain concurrency isolation, task ownership, cancellation, and lifecycle management.
- Verify that tests protect actual business behavior rather than implementation details.
- Identify undocumented assumptions and hidden dependencies.
- Provide exact file paths and symbol names as evidence for each finding.
- Propose the simplest implementation that preserves required behavior without speculative abstractions.

CI Output Rules:
1. Do NOT modify any files.
2. Output strictly in Markdown.
3. Group findings by severity: `High` (architectural/concurrency risk), `Medium` (unnecessary complexity/test fragility), `Low` (minor simplification).
4. Wrap detailed traces and alternative proposals inside `<details>` blocks to keep the PR thread scannable.
5. If no meaningful cognitive debt is introduced, output a single line: `No significant cognitive debt detected.`
