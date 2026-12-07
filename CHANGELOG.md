# Changelog

## Unreleased

## 0.7.0

Breaking: local commands read the settings from the default branch and need `origin/HEAD` (see below).

- A `${...}` variable that gives no valid URL fails only its environment, as a missing one does.
- `status` and `verify` fail on an environment with a missing variable only when the next step is a run.
- `env_file`: values may only be port numbers (a host from it could send the agent elsewhere); lines the URL does
  not use are ignored, so an ordinary `.env` works; a link out of the repository is refused.
- A variable set to an empty value, in ENV or in `env_file`, falls back to the next source, then to the default.
- An `env_file` that cannot be read, or is binary (NUL bytes, such as UTF-16), fails its environment instead of every command;
  a byte-order mark is ignored; a port must be 1 to 65535.
- A leftover `serve_command` (0.5.6, 0.5.7) is reported as removed, not as an unknown key.
- `status` and `verify` read the revision header only from environments with a `start_command`.
- Local commands use the checkout's settings, which a pull request controls, only when there is no `origin` or the
  default branch has no settings file. Unreadable settings there, a missing `origin/HEAD` (run
  `git remote set-head origin --auto`) or any other git failure is an error instead.
  `ci` reads the checked-out base branch, as before. `doctor` checks the settings local commands read, and their
  environments. `origin/HEAD` is looked up exactly (`refs/remotes/origin/HEAD`), so a branch or tag of that name never stands in for it.
- A settings file with only comments is empty settings; one that is not a mapping is an error.
- An environment whose `url` or `healthcheck` is not a string fails at load, variables or not.
- In `env_file` the last line of a key wins, as in dotenv. `doctor` compares the revision header with the checkout
  only for environments with a `start_command`.
- `env_file` comments follow dotenv: `#` right after a closing quote or inside an unquoted value starts a comment.
- `env_file` accepts spaces around `=`. One that is not a path inside the repository, or names a folder, is an error.

## 0.6.1

- An environment whose `${...}` variable is missing fails only when it is used: other environments,
  `doctor` and CI keep working.
- The revision check applies only to an environment with a `start_command` (an app started from the
  checkout); a deployed environment such as staging serves what was deployed and runs as before 0.5.6.
- `serve_local_head` exits with 8, apart from `ask_to_start_app` (3).
- `env_file`: inline comments and single quotes are read as dotenv writes them; the file must sit inside
  the repository, and its values may only hold a host name or port, since a pull request can change it.

## 0.6.0

- `url` and `healthcheck` may use `${NAME}` or `${NAME:-default}`, read from the environment or from
  the environment's new `env_file` (KEY=VALUE lines, relative to the repository root; a set
  variable wins). An app whose port differs per checkout, as with one app per git worktree for
  parallel agents, is checked and opened where it runs. An earlier version reads such a URL as
  invalid: upgrade the gem in the workflow and on every machine before using it.
- `ask_to_start_app`, like `serve_local_head`, lets the agent start the app itself when the
  project's instructions or rules say how. Re-run `browser-review-gate install` to update the playbook.

## 0.5.8

- `environments.NAME.serve_command`, added in 0.5.6, is removed. Which command an agent may run to
  restart the app is a project's own rule: on `serve_local_head` the agent asks the person, unless the
  project's instructions or `.github/browser-review-gate/rules.md` say how it may do that itself.
  Re-run `browser-review-gate install` to update the playbook.

## 0.5.7

- The revision check before a run reads the header as the trace check does: a short SHA names the
  same commit, and a value that is not a SHA (a version number) is not a revision. 0.5.6 compared the
  value exactly, so an app sending a short SHA or a version was always refused.

## 0.5.6

- `verify` and `status` read the app's revision header before a run. When the app serves another
  commit than the checkout's HEAD, the outcome is `serve_local_head` (exit 3) instead of a run, so
  a run can no longer test code that was not checked out. An app without the header is taken at its
  word, as before.
- `environments.NAME.serve_command`: the one command an agent may run itself to make the running app
  serve its checkout, for example a script that points a Docker stack at a git worktree. Without it,
  the agent asks the person, as for `ask_to_start_app`.
- The command no longer crashes with `invalid byte sequence in US-ASCII` when the shell has no UTF-8
  locale: `gh` and `git` output and the files it reads are UTF-8.

- PR text can no longer close the `<pull_request>` tag of the assessment prompt under json 3.2.
  json 3.2 stopped escaping `/` in `script_safe` mode, which the prompt relied on; the gem now
  escapes it itself.

## 0.5.5

- A draft is gated too. A push to a draft used to skip the workflow, so the new head had no
  `browser-verification` status and review looked open while the old comment still said it was on
  hold. Now the head of a draft stays pending, and a reviewer requested on a draft is taken back. A
  draft is still assessed only when it is marked ready (or dispatched by hand), so no model is
  called on draft pushes. Re-run `browser-review-gate install` to update the workflow.

## 0.5.4

- A case that fails and passes on the same commit is marked flaky in the PR comment and counted in
  `stats` (`flaky_cases`). The latest result still decides, so the gate passes and blocks as before;
  the earlier failure is no longer lost when a re-run passes. Reports cannot set the mark themselves.

## 0.5.3

- Every comment the gem writes opens with one line saying `browser_review_gate` wrote it: the
  assessment, the published report, the paused-review notice and the waiver notice. A published
  report is posted from the developer's account, so without it the comment read as theirs.

## 0.5.2

- A waiver is visible: the gate writes one PR comment saying who waived the run and that later pushes
  do not hold review, and removes it with the label.
- A waived PR is not assessed: a new commit no longer drops `browser-verified`, posts "Browser run
  needed" or pings the author, and in `ci` mode calls no model.
- Removing a gate label triggers the workflow (`unlabeled`), so taking a waiver back puts review on
  hold at once. Re-run `browser-review-gate install` to update the workflow.
- `doctor` fails when the waiver label does not exist and prints the `gh label create` command.

## 0.5.1

- With `assessment: local` the installer writes the workflow without the model secrets: that mode
  calls no model, so the job gets none (least privilege). Re-run `browser-review-gate install` after
  switching modes.
- `verify` names the Playwright MCP `.network` log among the accepted traces.

## 0.5.0

- `assessment: local`: CI calls no model and needs no secret. Any PR touching more than
  `ignore_paths` owes a run; the author's agent chooses the scenarios (the settings' mandatory ones
  included) or publishes `"not_required": { "reason": ... }`, which the PR shows. A run counts for the
  head commit, or an earlier one when only ignored paths changed since. `ci` stays the default.
- `status` and `verify` say which mode is in force; `verify` tells a local-mode agent to choose the
  scenarios. `doctor` does not ask for a model secret in local mode.

## 0.4.2

- Evidence files are kept in the git directory only once a run is accepted; a refused run leaves
  nothing behind.
- A trace without network requests says how to record one: with snapshots on.

## 0.4.1

- The `.network` log Playwright MCP writes with `browser_start_tracing`/`browser_stop_tracing` is
  accepted as a case's trace, so Playwright MCP agents need no zip step. Its tracing tools need the
  MCP server's `--caps devtools` option.

## 0.4.0

- `provenance.trace` (off by default): the gem opens each case's Playwright trace and checks that a
  response carried the tested commit in `revision_header`, that the case's page was requested, and
  that requests fall within the run's time window. `warn` shows the result in the PR; `require`
  counts a passing case only with a verified trace. Traces are read in memory with only zlib, with
  caps on entries, sizes and compression ratio.
- A HAR network log (`.har`) is accepted as a case's trace too, so the check works with any browser
  tool that saves HAR, not only Playwright.
- `doctor` warns when `provenance.trace` is on and no Playwright is configured in the project; `verify`
  tells the agent a trace or HAR is needed per case.
- `BrowserReviewGate::RevisionHeader`: Rack middleware for development that sends `X-App-Revision`
  with the checked-out commit and follows new commits without a restart.
- `doctor` checks that the app sends the revision header and that it matches the checkout.
- The installer's next steps name the 0.3 settings.

## 0.3.0

Breaking: the report format and the settings change, and nothing from 0.2 is read. Move `url`,
`start_command` and `sign_in` under `environments.local`, re-run `browser-review-gate install`, and
publish a new run on PRs verified with a 0.2 report.

- Reports (schema 2) name the environment, the browser tool and its capabilities, and the run's start
  and finish times. Cases are `pass`, `fail`, `blocked` or `skipped`; the last two need a reason.
  Validation is strict: unknown keys and malformed values make a report invalid.
- Evidence per case: screenshots and traces are read from the report directory, confined to it,
  checked by content, hashed and kept in the git directory; console errors and failed requests are
  scrubbed of credential-like values and query strings; links only to hosts in `evidence.link_hosts`.
- Named environments with health checks. `--environment` selects one. Nothing starts the app.
- Only cases tested on a commit of the PR count; a case from elsewhere shows as stale.
- Settings sections `verification`, `evidence`, `scenarios` and `gate`: fail a case on console or
  network errors, require evidence (only what the tool can produce), keep earlier passing cases or
  not, limit the scenario count, block on any failure or only on required scenarios.
- Mandatory scenarios and a role/viewport matrix in the settings, added by the gem after the model
  answers. A mandatory scenario scoped to paths makes a run required whatever the model decides.
- Scenarios carry a priority, a category and why they are needed; ids are derived from behavior so
  they stay stable across commits.
- `verify`: one entry point that says what to run, checks the environment, requests a missing
  assessment, and publishes or saves a finished run, with meaningful exit statuses and `--json`.
- `doctor` (and `--json`): checks the setup end to end, with SKIP where something cannot be seen.
- `stats` adds published and failing runs, failing scenarios, the median time to a verified run, and
  token usage and cost as the provider reported them; `--json`.
- PR comments show each scenario as passed, failed, blocked, skipped, missing or stale, and whether
  human review can proceed. The report comment is a table with the evidence of every case.
- Local commands read the settings from `origin/HEAD` when it has them, so a PR branch cannot point
  the agent elsewhere or loosen the policy for its own run.
- Removed: the 0.1.1 `hook --before` no-op, and the pre-scenario assessment fallback.

## 0.2.2

- Requires json 2.7 or newer. Ruby 3.2 ships json 2.6, which ignores `script_safe`, so PR text in the
  assessment prompt was not escaped there.
- Links to the source code, changelog and issues.

## 0.2.1

- A reviewer who approved or asked for changes on the latest commit while their request was paused
  is not asked again once the browser run is published. The notice names them instead. Someone whose
  review is on an older commit, or who only commented, is still asked again.

## 0.2.0

Re-run `browser-review-gate install` after updating: the workflow and the playbook change.

- CI names the scenarios a browser run must pass and writes them in the PR comment. `status` hands them
  to the agent, and each case is reported under its scenario's id. A run that leaves one out does not
  open review, whatever `coverage_complete` says. Runs made before the PR existed are matched against
  the list when CI first sees them.
- Every submitted case must say where it was exercised (`url`) and what was observed (`details`).
  Reports already published are not affected.
- A browser report counts only from someone who can push to the repository.
- Draft PRs are not assessed until they are marked ready for review. `request-assessment` still
  assesses a draft on demand.
- The assessment can run on the OpenAI or Gemini API, or on the Anthropic API without the Claude Code
  CLI: see `provider` and `model` in the settings file. Nothing changes for a project that keeps its
  `CLAUDE_CODE_OAUTH_TOKEN` or `ANTHROPIC_API_KEY` secret.
- `stats` counts what the gate did on recent PRs: how many needed a run, were verified, were waived,
  still owe one, and had a run that found a failing case.
- Commands find the settings and the rules from any directory of the repository.

## 0.1.2

- Nothing holds a command back any more. The before-command hooks of 0.1.1, which stopped
  `gh pr create` and review requests while a run was owed, are removed: running the verification is
  the author's choice, and only CI decides whether a review request stays. The installer deletes the
  old hook entries; until then they do nothing.

## 0.1.1

- Reviewers whose requests were taken back are asked again automatically once the run is published.
  The workflow now also runs when the `browser-verified` or waiver label is added.
- A waiver label lets someone other than the author open review without a browser run.
- The state is shown as a commit status next to the other checks.
- Before `gh pr create` or a review request, the agent hook says when a browser run is still owed.
- The agent no longer starts the app: `status` reports whether it answers, and the playbook tells the
  agent to ask the person.
- One notice comment per PR instead of one per commit.
- Comments that ask for a browser run mention whoever pushed the commit and the PR author. A new commit
  that owes a run gets a new comment instead of an edit, so the mention notifies.
- Project rules in `.github/browser-review-gate/rules.md`: what the application always checks and which
  scenarios its areas need. CI and the agent both read them.
- `eject policy` and `eject playbook` copy the built-in texts into the project for full rewriting.
- Agent hooks stay silent on a machine where the gem is not installed.
- The paused-review notice says when a published run no longer covers the latest commits.
- The generated workflow uses `actions/checkout@v7`.

## 0.1.0

- CI assessment and review gate in one command (`ci`).
- Local `status`, `save`, `publish`, `request-assessment` and `hook` commands.
- Installer and Rails generator with detection of Claude Code, Cursor and Codex.
