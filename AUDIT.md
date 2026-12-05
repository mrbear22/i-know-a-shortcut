# Repeatable architecture audit

## Purpose

Run a strict, evidence-based review of the repository against the project standard. The audit measures whether the implemented project follows its own architectural contract, whether modifiability is real rather than aspirational, and whether recent changes have introduced architectural regression.

This file is not part of normal task context. Read it only when an audit is explicitly requested.

## Operating rules

1. Read-only review. The only checkout write is one new Markdown report under `audit/results/`. Leave source, assets, project configuration, and tests untouched. Use isolated temporary paths outside the checkout for checks that need them.
2. Inspect the actual repository and identify its engine, languages, frameworks, asset pipeline, build system and test commands from evidence. Do not assume Unity, Unreal, Godot or any other stack.
3. Read the project standard in `AGENTS.md` and all three architecture guides it links. The audit must evaluate the repository against those principles, not replace them with personal preferences or fashionable patterns.
4. Inspect source, configuration, content definitions, Blender files/exports, import tools, tests and build/CI configuration as applicable. Do not limit the review to a few obvious scripts.
5. Use searches, dependency analysis, tests and validators where available. Follow important references across subsystem boundaries.
6. Every material finding must include evidence: file path plus line/section, asset path/ID, dependency path, test output or a clearly described reproducible observation.
7. Never invent profiling results, test coverage, engine capabilities or missing behaviour. When evidence cannot be obtained, mark the item UNVERIFIED.
8. Distinguish an architectural violation from a justified implementation detail. Generic algorithms and runtime-computed transforms are not content-specific hardcoding.
9. Do not recommend adding a framework, abstraction or process unless it solves a demonstrated problem at this project's scale.
10. Do not automatically fix findings. Produce an actionable report for a separate, explicitly approved implementation task.

## Audit modes

### BASELINE

If there is no previous report, perform a broad repository-wide audit. Establish the actual architecture, current compliance and known blind spots. Save it as the baseline.
### PERIODIC

If previous reports exist, read the latest report and compare it with the current repository. At minimum:
- inspect changes since the previous audit (use Git history/diff when available; otherwise state the limitation);
- re-check every previously Critical/High finding and every previously agreed architectural invariant;
- scan all major architecture boundaries for newly introduced violations, not only changed files;
- run relevant existing validators and foundational tests when they can run without repository writes;
- compare current scores/statuses and identify regressions, improvements and unresolved findings;
- compare probe G measurements with the previous report and state growth per script.
A periodic audit must not assume that an old finding remains valid or is fixed. Re-check the evidence in the current repository.
### DEEP

Perform a repository-wide re-examination after major architecture changes, before a major release, or when explicitly requested. Revisit all sections of the project standard, not only the changed areas.

If the user does not specify a mode: use BASELINE when no report exists; otherwise use PERIODIC. Do not silently substitute a narrow code review for a requested DEEP audit.

## Audit procedure

1. Establish the audit snapshot
Record:
- date/time;
- Git branch and commit hash, if available;
- working-tree cleanliness and uncommitted changes;
- engine/toolchain versions where discoverable;
- audit mode;
- previous report used for comparison, if any.
Do not treat uncommitted changes as part of a committed baseline without clearly recording that fact.
2. Map the real project
Identify and briefly map:
- runtime modules and their responsibilities;
- content/data formats and registries/loaders;
- Blender source assets and export/import pipeline;
- procedural generation architecture and authoring inputs;
- character, rig and animation pipeline;
- item/interaction architecture;
- multiplayer/state ownership architecture;
- tests, validators, build and CI pipeline.
If a category is absent or not applicable, explain why. Do not infer the existence of a system from documentation alone.
3. Evaluate compliance with the project standard
For each relevant principle, assign exactly one status:
- PASS — supported by direct evidence and, where practical, a successful test.
- PARTIAL — some parts comply, but gaps or exceptions remain.
- FAIL — direct evidence demonstrates a violation.
- UNVERIFIED — insufficient evidence or no safe way to verify.
- N/A — genuinely not applicable; explain why.
Do not use PASS merely because no violation was found in a superficial search. A claim about removability, extensibility or determinism requires tracing the relevant path or testing it.
4. Required architectural probes
Explicitly trace these scenarios through code, data, assets, tools and references. Do not answer hypothetically.

A. Add and remove a representative content pack
- Select a shipped content example from repository evidence. Trace its definition, assets, registration, runtime references, and applicable UI, animation, interaction, save and network links.
- Determine what adding comparable content requires and whether removal would leave dangling references or break loading or saves.
- If the content is coupled to core code and has no independent pack, cite the coupling. Mark any unexecuted part of the probe UNVERIFIED.
B. Edit authored transforms in Blender
- Trace a model/item/character transform or attachment point from Blender source through export/import to runtime use.
- Identify whether code contains duplicate offsets or overrides that prevent Blender from being the source of truth.
C. Add an animation
- Trace a clip from authoring/import to runtime selection and evaluation.
- Determine whether a new supported clip can be added/mapped through content data, or requires a named-character/item code branch.
D. Add a character
- Determine what rig contract, metadata, assets and definitions are required.
- Identify all code locations that must change and whether those changes are generic infrastructure or per-character exceptions.
E. Add a biome/map module
- Trace Blender-authored geometry, sockets, splines/markers, metadata and constraints into the procedural generator.
- Determine whether the runtime generator is generic and data-driven or contains biome/segment-specific layout logic.
- Check seeded reproducibility, compatibility constraints, connectivity/clearance validation and failure handling.
F. Install and remove a mod/content pack
- Trace manifest discovery, dependency resolution, validation, registration, asset resolution, conflicts/overrides and removal.
- Determine whether built-in content follows the same path as third-party content.
G. Concentration of responsibility
- Measure every runtime script (lines, functions, member variables and constants, branch statements) and list the ten largest with these numbers, including untracked files.
- For each script over 1,000 lines or 60 functions, name every subsystem it owns state or behavior for (for example input, items, combat, vehicles, rescue, networking, camera, HUD). Group by the state it writes, not by function names alone.
- Determine whether one change in a typical feature (an item, a weapon, an interaction) must edit this script, and cite the lines.
- Identify branches that dispatch on content IDs, item kinds or behavior strings instead of definitions or capabilities.
- Track the same scripts across renames and splits. A moved file is the same finding.
For every probe, list the exact files/assets involved, required code changes, failure risks and test evidence. If a scenario cannot be executed safely, mark it UNVERIFIED and explain what blocks verification.
5. Search for content-specific hardcoding
Search systematically for:
- named item/character/biome/level checks in generic systems;
- content-specific numeric properties embedded in source;
- hard-coded transforms, attachment/grip offsets, spawn positions and map placements;
- per-character/per-item animation branches;
- central enums or registries that require code edits for each content addition;
- biome-specific generator branches and hand-authored map layout in code;
- direct asset references that bypass content discovery/manifests;
- duplicated definitions or conflicting sources of truth.
Review each match in context. Do not flag generic math, generic defaults, algorithm constants or runtime-computed transforms as violations without showing why they encode authored content.
6. Evaluate engineering health
Assess only what is relevant and evidenced in this project:
- module boundaries, dependency direction and change propagation;
- data schemas, validation, versioning and migrations;
- content/Blender pipeline reproducibility and diagnostics;
- the existing foundational checks and the contracts they actually verify;
- build reproducibility, CI checks, code review gates and release/rollback process;
- logging, crash diagnostics and bug reproducibility;
- CPU/GPU/memory/network performance measurement and budgets;
- third-party dependency health, licenses and security-sensitive boundaries;
- documentation and architectural decision records;
- technical-debt tracking and regression prevention.
Do not penalize the project for not using a practice that is unjustified at its current scale. Do penalize missing controls when they are necessary to protect a stated project principle.
7. Run checks carefully
- Discover the project's documented test/validation commands before running anything.
- Use existing safe, non-mutating checks. Follow the test policy in `AGENTS.md`. Audit probes are evidence-gathering tasks and do not require new tests.
- Do not run commands likely to rewrite assets, regenerate project files, modify source or update dependencies as part of a read-only audit.
- If a test requires a build or writes generated files, run it only when the repository provides a safe isolated/temp output path; otherwise report it as not run.
- Record exact commands and outcomes. A test that was not run is not a passing test.

## Scoring

Do not collapse the entire project into one flattering or alarming number. For each domain, report:
- status: PASS / PARTIAL / FAIL / UNVERIFIED / N/A;
- maturity score from 0–5, with a short reason;
- evidence confidence: HIGH / MEDIUM / LOW;
- trend versus previous audit: IMPROVED / UNCHANGED / REGRESSED / NEW / UNKNOWN.
Use this maturity scale consistently:
- 0 — Absent/broken: no credible implementation or clear architectural violation.
- 1 — Ad hoc: works through manual steps, special cases or undocumented assumptions.
- 2 — Basic: a repeatable approach exists but has important gaps and weak enforcement.
- 3 — Established: documented, reasonably consistent and covered by some validation/tests.
- 4 — Strong: reusable, well-bounded, tested and integrated into normal development checks.
- 5 — Enforced/evolutionary: automated controls detect regression; changes can be made safely and repeatedly with clear diagnostics.
A high score requires evidence, not good intentions or documentation alone.

## Required report format

Save one Markdown report to

`audit/results/YYYY-MM-DD_<commit-or-no-git>_<BASELINE-PERIODIC-DEEP>.md`

Create `audit/results/` when saving the report. Preserve all earlier reports. If the filename already exists, append a unique suffix and use an exclusive create. Use the most recently saved report for comparison when one is required.

Use the following section names as Markdown level-two headings. Keep the executive summary and limitations brief.
1. Snapshot — date, commit/branch, working-tree status, toolchain, mode and previous report.
2. Executive summary — current state, most important risks and whether architecture is trending better or worse.
3. Project map — actual systems, boundaries and content pipeline discovered.
4. Compliance matrix — each applicable principle with status, maturity (0–5), confidence, trend, and evidence.
5. Required architectural probes — results for A–G above.
6. Findings — each with severity, evidence, impact, reproduction/verification method and recommended direction.
7. Regression comparison — resolved, persistent, regressed and newly discovered findings. Do not mark resolved without current evidence.
8. Prioritized remediation plan — ordered by risk and leverage; distinguish necessary architectural work from optional improvements.
9. Checks executed — exact commands, tests, validators and results, plus checks not run and why.
10. Limitations and unknowns — anything that could not be verified.
Severity definitions:
- CRITICAL: breaks a non-negotiable foundation or makes content removal/mod support unsafe; causes serious data loss, security, multiplayer integrity or release risk.
- HIGH: materially blocks modifiability or causes wide change propagation, systemic regressions or unreliable authoring/build workflows.
- MEDIUM: creates recurring friction, inconsistent patterns or avoidable technical debt with bounded impact.
- LOW: localized maintainability or documentation issue with limited immediate impact.
Each finding must name the affected principle from the project standard. Recommendations must be specific to the evidence and must not prescribe a rewrite without explaining why.
A script that owns state for three or more unrelated subsystems is at least HIGH. It must appear in the executive summary as a structural risk with its measurements, and the remediation plan must propose module boundaries, state owners and a split order. Do not reduce it to a side effect of another finding.

## Completion criteria

The audit is complete only when:
- the report exists at the required path;
- all applicable principles have an explicit status;
- required probes A–G are addressed;
- findings are evidence-backed and separated from unknowns;
- previous findings are compared when a previous report exists;
- no source, asset or configuration changes were made.
In chat, return the report path, most serious findings, and verification limitations. Keep the full report in the file.
