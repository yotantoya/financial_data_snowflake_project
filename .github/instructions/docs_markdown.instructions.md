---
description: Standards for all documentation Markdown files in docs/, README files, and EDA findings
applyTo: "{docs/**/*.md,**/README.md,instructions.md}"
---

# Documentation Standards

## docs/ Files
The `docs/` folder contains three canonical documents — do not add new top-level docs files without updating the README:
- `eda_findings.md` — EDA narrative: findings, SQL evidence, BRD decisions
- `canonical_data_model.md` — Kimball modelling rationale and dimensional specs
- `architecture_and_dataops.md` — Snowflake architecture, AWS Well-Architected alignment

## EDA Findings Format
Each finding in `eda_findings.md` must follow this pattern:
1. Finding name and EDA query ID (e.g. `[EDA-A-C-03]`)
2. Description of the anomaly observed
3. The exact SQL query that surfaced it
4. The resulting Business Rule Decision (BRD-XX)

## Mermaid Diagrams
- Data flow diagram uses `flowchart LR`
- ER/relational diagram uses `erDiagram`
- Always validate diagram syntax before committing
- Diagrams live inside `eda_findings.md` — not as standalone files

## Table Formatting
- Use GitHub-flavoured Markdown tables
- Header row always present; alignment pipes optional
- BRD tables: columns are `BRD`, `Rule`

## Heading Hierarchy
- H1 — document title only (one per file)
- H2 — major sections
- H3 — subsections
- Never skip levels

## Code Blocks
- Always specify the language: ` ```sql `, ` ```yaml `, ` ```bash `
- SQL code blocks in docs must be runnable as-is (no pseudocode)

## Tone
- Present tense for current-state descriptions ("The pipeline ingests...")
- Past tense only for EDA findings ("The EDA revealed...")
- Avoid first person; use "the pipeline", "the model", "the team"
