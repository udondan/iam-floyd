# Contributing

## Setup

[mise](https://mise.jdx.dev/) installs Node.js and Bun in the versions of `mise.toml`, the only place where they are pinned. Bun is the package manager.

```sh
mise install
mise run install   # removes node_modules and built files, then bun install
mise run emit      # emits the service classes from the model
mise run build     # emit, then compiles lib/ into .js and .d.ts files
```

For the git hooks you also need [qlty](https://docs.qlty.sh/cli/quickstart) and [jq](https://jqlang.org/download/). Install the hooks once per clone, before your first commit (`bun install --cwd tooter --frozen-lockfile` installs the dependencies qlty needs for `tooter/`):

```sh
mise run hooks
```

`mise run hooks` links the scripts of `.githooks/` into the hooks directory shared by all worktrees. Run it again in the main checkout after a hook was added. Never bypass them with `--no-verify`, and never set a repository-local `core.hooksPath`. Two hooks are installed:

- pre-commit: what CI checks fast, in the versions of CI: eslint (naming convention), the exact versions of the dependencies and `qlty check --all` (`bin/lint --fast`), then the qlty smells that are new against `origin/main`. It emits the service classes first when they are missing or the commit changes `lib/generated/model/` or `lib/generator/`. It aborts with a message when `node_modules`, `tooter/node_modules`, qlty or jq is missing.
- pre-push: `mise run lint`, all linters of the `lint` job of CI, which adds the slow ones (doc8, gofmt, `dotnet format`, checkstyle) to the pre-commit checks.

Tests, coverage, CodeQL and Trivy run only in CI.

`mise tasks` lists all tasks. `mise run lint` and the packages of the other languages also need uv, Go, the .NET SDK, Java and Maven. Every dependency in a `package.json` has an exact version, without `^` or `~`, and `mise run lint` checks that. The root and `test/` have no lock file. The actions in the workflows are pinned to commit SHAs with the version as comment, except our own (`udondan/*`), which are used by their major tags.

## Generated code

Never edit the files in `lib/generated/` by hand. The generator in `lib/generator/` scrapes the AWS documentation into one model per service in `lib/generated/model/`, and emits the service classes from that model. `mise run generate` or `mise run emit` overwrite manual changes.

```sh
mise run generate         # scrape the AWS documentation into the model and emit, with a cache of 25 hours
mise run generate-force   # the same without the cache
mise run emit             # emit only, from the committed model
```

The AWS documentation sometimes has errors, like a wrong ARN or a condition key with an example name. Fix them in `lib/generator/fixes.ts`, keyed by the slug of the documentation page of the service, and run `mise run generate-force`.

The hand-written code is in `lib/shared/` (the policy statement and the policy documents), `lib/collection/`, `lib/generator/`, `bin/`, `test/` and `examples/`.

## Code for other languages

The hand-written TypeScript in `lib/shared/` and `lib/collection/` is transpiled to Python, Java, C# and Go for the standalone packages. The transpiler supports only a narrow subset of TypeScript and fails with file and line on anything else. Rewrite the code in supported constructs rather than extending the transpiler for a single case.

Every example in `examples/<name>/` has a file in every language (`.ts`, `.py`, `.java`, `.cs`, `.go`) and the expected output in a `.result` file. The tests run all of them.

## Tests

```sh
mise run test-unit                         # unit tests of lib/generator and bin with vitest, fails below 100% coverage
mise run test-typescript                   # runs the examples and compares their output with the .result files
mise run coverage                          # the examples, the scenarios of test/transpile/ and the policy converter with coverage
mise run regenerate-code-example-results   # writes the .result files after an intended change of the output
mise run test-transpile                    # transpiles the core and runs the scenarios and examples in every language
```

`bunx vitest run <file>` runs single unit test files. The unit tests use no network and write nothing into the repository.

`mise run cdk` turns the working tree into the CDK variant (`cdk-iam-floyd`), and `mise run uncdk` reverts it with `git stash`. In the CDK variant, `mise run test-typescript-cdk`, `mise run coverage-cdk`, `mise run lint-cdk`, `mise run package-jsii` and `mise run test-jsii` test it and its jsii packages. `LANGUAGES=python` limits the languages of the tasks that build or test other languages.

CI requires 100% coverage of the hand-written code, of the whole project and of the changed lines. Close gaps preferably with scenarios in `test/transpile/scenarios.json`, which test all languages, and remove dead code rather than excluding it.

## The AWS account

Some targets use the AWS credentials in your environment and change the account. Use a test account only.

- The examples of `mise run test-typescript` and `mise run coverage` create and delete their policies as IAM policies under the path `/iam-floyd-test/`, or as bucket policies on S3 buckets named `random-bucket-for-floyd-*`. Set `IAM_FLOYD_SKIP_DEPLOY=1` to run them without AWS.
- `mise run clean-test-resources` deletes the test policies and buckets that cancelled or failed runs left behind, if they are older than an hour.
- `mise run cdk-test` deploys a CloudFormation stack with the AWS CDK and destroys it again.
- `mise run index-managed-policies` reads the AWS managed policies with the IAM API. `mise run index-service-principals` creates and deletes the role `iam-floyd-service-principal-check` to check the service principals.

## Lint

```sh
mise run lint       # all linters, as in CI
mise run lint-fix   # fixes what can be fixed
```

qlty (`.qlty/qlty.toml`) runs most linters: oxlint with types (`.oxlintrc.json`), prettier, markdownlint, yamllint, actionlint, zizmor, shellcheck, shfmt, ruff, golangci-lint, bandit, radarlint and gitleaks, in the `qlty` CI job and in the pre-commit hook (`mise run hooks`, see Setup). `qlty check --all` runs them (`--filter <plugin>` one, `qlty fmt --all` formats); install the dependencies and run `mise run emit` before, as oxlint needs the types. `bin/lint` runs the rest: eslint, which runs only `@typescript-eslint/naming-convention` (oxlint does not have it), a check of the exact versions, doc8, gofmt, `dotnet format` and checkstyle, and locally also `qlty check --all`. Locally, linters whose runtime (uv, Go, .NET, Maven) is missing are skipped; in CI they fail. The versions of the linters are pinned in `package.json` and `lint/`.

qlty also checks code smells, and the `qlty` CI job fails a pull request that adds new ones. Run `qlty smells --all` locally. Restructure code with smells rather than raising the limits.

## Documentation

The documentation is built with Sphinx from `docs/source/` and published on [Read the Docs](https://iam-floyd.readthedocs.io/). `mise run docs:install` installs Sphinx into `docs/.venv`, and `mise run docs` then builds the documentation into `docs/build/`. Keep the README, the documentation and `skills/iam-floyd-usage/SKILL.md` in step with the code.

## Commits

Work on a branch and open a pull request. Pull requests are squash merged with their title as commit message, and `.github/workflows/pr-conventional-title.yml` checks that the title follows [Conventional Commits](https://www.conventionalcommits.org/):

- `feat:` for new features of the packages, including new services, actions and managed policies from AWS.
- `fix:` for bugs in the packages.
- `build(deps):` for updates of runtime dependencies.
- `chore:` for tooling, CI and dev dependencies, `chore(deps):` for updates of dev dependencies.
- `docs:` for documentation, `refactor:` and `test:` for changes that don't change the packages.

The scheduled workflows `generate.yml` and `index-managed-policies.yml` open pull requests with the titles `feat: add latest IAM updates from AWS` and `feat: update AWS managed policies and service principals`.

## Releases

release-please derives the version and the changelog from the commit messages. It keeps a release pull request open, and `automerge-schedule.yml` enables auto-merge on it every Monday. The merge creates the tag and a draft release, and starts `publish.yml`, which publishes the packages to npm, PyPI, NuGet, Maven Central and the Go module proxy of this repository. Don't change the version by hand.
