# AGENTS.md

Instructions for coding agents. `CLAUDE.md` is a symlink to this file.

Read [CONTRIBUTING.md](CONTRIBUTING.md) before you change anything: its rules for setup, tests and commits apply to agents too. Run `mise run hooks` before the first commit, and never bypass the git hooks with `--no-verify`.

This file provides guidance to AI agents when working with code in this repository.

## Project Overview

IAM Floyd is an AWS IAM policy statement generator with a fluent interface. It generates TypeScript classes for all AWS services and their actions, resources, and condition keys from AWS documentation. The project supports both standalone usage (`iam-floyd`) and AWS CDK integration (`cdk-iam-floyd`).

## Core Architecture

### Generated Code Structure

- `lib/generated/model/` - Service model per AWS service (JSON, committed). The single source of truth for all generated code
- `lib/generated/policy-statements/` - TypeScript class per AWS service, emitted from the model (not committed)
- `lib/generated/index.ts` - Re-exports all service classes (emitted, not committed)
- `lib/generated/aws-managed-policies/` - Generated AWS managed policies (committed)
- `lib/generated/aws-service-principals/` - List of AWS service principals (`principals.json`, committed) and the class `AwsServicePrincipal` emitted from it (`index.ts`, not committed)
- `lib/shared/` - Hand-written core: `PolicyStatement`, `PolicyDocument`, `All`, `Operator`, `AccessLevel`
- `lib/collection/` - Predefined policy collection utilities
- `lib/generator/` - Scrapes AWS docs with `cheerio` (`scrape.ts`) into the model (`model.ts`), and emits TypeScript from the model with `ts-morph` (`emit/typescript.ts`), and the index of the policy converter (`emit/converter.ts`). `emit/shared.ts` and `emit/overloads.ts` have what the emitters of the other languages share, `service-principals/` collects the service principals

### PolicyStatement Inheritance Chain

Built in 10 numbered layers (`lib/shared/policy-statement/`):

```text
1-base → 2-conditions → 3-actions → 4-resources → 5-effect
       → 6-arn-defaults → 8-principals → 10-final (PolicyStatement)
```

Each `*.CDK.ts` file is the CDK variant of that layer (swapped in by `bin/mkcdk.ts`).

The policy documents (`lib/shared/policy/`) build on `1-base`, which holds the statements: in the CDK variant (`1-base.CDK.ts`) `PolicyBase` extends `aws_iam.PolicyDocument` and reads its private `statements`. `PolicyDocument` in `2-final.ts` takes the maximum size and the statements, estimates the size of the policy like the AWS CDK (ARNs with tokens count as `arnSizeEstimate`, 150, actions with tokens as 20), plus the parts the AWS CDK leaves out (`Version`, braces, `Sid`, principal keys), validates it against the maximum size, and splits it first fit like `PolicyDocument._splitDocument` (the protected `splitDocument`). `3-documents.ts` has one subclass per type of policy (`ManagedPolicyDocument`, `InlineRolePolicyDocument`, `S3BucketPolicyDocument`, …), which takes only the statements; only `ManagedPolicyDocument`, `ServiceControlPolicyDocument` and `ResourceControlPolicyDocument` have a public `split()`.

### Dual Package Strategy

One codebase produces two npm packages:

- `iam-floyd` - Standalone (uses built-in base class)
- `cdk-iam-floyd` - Extends `aws_iam.PolicyStatement` from AWS CDK

`bin/mkcdk.ts` transforms between variants by swapping `*.CDK.ts` files and emitting the CDK variant of the service classes from the model.

### README of the Packages

`README.md` has the example in every language, marked with `<!-- language: <language> -->` … `<!-- /language -->` (TypeScript first, the others in `<details>`), and the installation of all packages, marked with `<!-- install -->` … `<!-- /install -->`. Each package gets a README with only its language: `lib/generator/readme.ts` puts the example of the language in place of the TypeScript one, without `<details>` (which PyPI, NuGet and pkg.go.dev don't render), renames the imports for `cdk-iam-floyd`, and replaces the installation with that of the package. It fails if a marker or a language is missing. `mise run package` and `mise run publish` pack README.md in TypeScript and restore it afterwards, `bin/transpile.ts` writes `python/README.md`, `dotnet/README.md` and `go/iamfloyd/README.md` (not committed), and `mise run package-jsii` runs jsii-pacmak once per language, after `bin/readme.ts --jsii <language>` set the readme of the `.jsii` to it; at the end it is TypeScript again, for npm and Construct Hub.

### CDK Constructs in `on*()` Methods

In the CDK variant, the `on*()` method of a resource type with a single required placeholder also takes a construct, if aws-cdk-lib has a reference interface for it (`aws-cdk-lib/interfaces`, e.g. `onFunction(fn)` with `interfaces.aws_lambda.IFunctionRef`). The method then uses the ARN of the reference (`fn.functionRef.functionArn`), or, if the reference has no ARN, its identifier in place of the placeholder. `lib/generator/cdk-refs.ts` matches the resource types of the model with the reference interfaces of the installed aws-cdk-lib (service prefix ↔ module, resource type ↔ interface) and writes them as `cdkRef` into the model; it runs with `mise run generate` and alone with `mise run cdk-refs`. `lib/generated/cdk-refs.json` (committed) has the interfaces in use and the minimum version of aws-cdk-lib, the peer dependency of `cdk-iam-floyd`, which is raised to the installed version only when interfaces are added, and the version of constructs this aws-cdk-lib requires, the other peer dependency (lower, NuGet fails with NU1605). Wrong matches are fixed in `fixes.ts` (`cdkModule`, `resourceTypes.<name>.cdkRef`).

### Other Languages (jsii)

`cdk-iam-floyd` is also packaged for Python, Java, .NET and Go with `jsii-pacmak`. The jsii compiler is not used: `lib/generator/emit/jsii/` writes the `.jsii` assembly from the model, and `bin/jsii.ts` adds the `jsii` targets to package.json, writes the assembly and appends the jsii type info to `lib/index.js`. The same `.jsii` is what Construct Hub renders the API docs from. jsii-pacmak runs with `--no-runtime-type-checking` and `bin/jsii-pack.ts` as pack command, which embeds an npm tarball without docs and `.d.ts` files in the packages.

`test/jsii/` builds `floyd-consumer`, a jsii library that depends on `cdk-iam-floyd`, and runs the same scenarios in TypeScript (the baseline, without jsii), Python, Java, .NET and Go against `test/jsii/expected.json`. It also runs the examples of the docs in each language, derived for `cdk-iam-floyd` by `variants.py` (see [Examples of the Docs](#examples-of-the-docs)), through the runners in `test/jsii/examples/`, and compares them to the `.result` files. Every example needs a file in every language.

Publishing: the npm package of `cdk-iam-floyd` includes the `.jsii` (`LANGUAGES=typescript mise run package-jsii`, then `mise run publish`), Python goes to PyPI and .NET to NuGet (both trusted publishing), Java to Maven Central (`bin/publish-maven`, signed bundle via the Central Portal API). Go has no registry: the module zip is written in CI by the action `udondan/goproxy-gh-pages/pack` (in the composite actions `package-iam-floyd` and `package-cdk-iam-floyd`, after the build) and attached to the GitHub release; a local build writes no zips. The action `udondan/goproxy-gh-pages/build` builds a static Go module proxy of both modules (`cdkiamfloyd` and the native `iamfloyd`) for the newest 30 releases, served by GitHub Pages under `udondan.github.io/iam-floyd/go` (job `publish-go-proxy`), and `udondan/goproxy-gh-pages/seed` has proxy.golang.org fetch the new versions (job `seed-go-proxy`).

### Native Packages (transpiled core)

The standalone `iam-floyd` is being built natively for other languages, without jsii and without Node.js. The hand-written code in `lib/shared/` (the core) and `lib/collection/`, the names of the AWS managed policies (`lib/generated/aws-managed-policies/iam-floyd.ts`) and the service principals (`lib/generated/aws-service-principals/index.ts`), are transpiled with ts-morph by `lib/generator/transpile/` (`index.ts` collects the files of a module in import order, one backend per language, a directory with modules by topic: `python/`, `java/`, `csharp/`, `go/`; `shared.ts` has the overloads, callbacks and binary operators of Java and C#). The only imports from outside a module are the generated service classes, imported from their file (e.g. `../generated/policy-statements/ec2`). The transpiler supports only a narrow subset of TypeScript: anything else fails with file and line, so rewrite the code in supported constructs rather than extending the transpiler for single cases. The service classes are emitted from the model by `lib/generator/emit/python.ts`, with the jsii naming rules (snake_case, `if_`, `in_`), into the package `statement/`, which imports a service on first access. `bin/transpile.ts` writes `python/iam_floyd/_shared.py`, `_collection.py`, `_aws_managed_policies.py`, `_aws_service_principals.py` and `statement/` (not committed). The package imports the collection, the managed policies and the service principals on first access. `python/iam_floyd/_js.py` is the hand-written runtime for JavaScript semantics (number formatting, `toISOString`, sorting by UTF-16 code units, regular expressions, `JSON.stringify`).

Java: the core, the collection and `AwsManagedPolicy` go to the package `com.udondan.iamFloyd`, the service classes (emitted by `lib/generator/emit/java.ts`) and `All` to `com.udondan.iamFloyd.statement`, in `java/src/main/java/` (not committed, except the hand-written runtime `Js.java` and `Json.java`, which writes the JSON like `JSON.stringify`). The classes of the statement are generic (`PolicyStatement<T extends PolicyStatement<T>>`, `Ec2 extends PolicyStatement<Ec2>`), so the fluent methods return the class itself. Optional parameters and union types become overloads, reserved words get a prefix (`doIf`, `doFor`), static properties become constants (`Operator.STRING_EQUALS`).

C#: the core, the collection and `AwsManagedPolicy` go to the namespace `IAM.Floyd`, the service classes (emitted by `lib/generator/emit/csharp.ts`) and `All` to `IAM.Floyd.Statement`, in `dotnet/src/IAM.Floyd/` (not committed, except the project `IAM.Floyd.csproj` and the hand-written runtime `Js.cs` and `Json.cs`). Like in Java, the classes of the statement are generic (`PolicyStatement<T> where T : PolicyStatement<T>`, `Ec2 : PolicyStatement<Ec2>`), optional parameters and union types become overloads and static properties constants. Names are PascalCase (`If`, `For`, `ToJSON`), public fields become properties (`Sid`), and the service classes hide methods of the core with the same name with `new` (e.g. `IfAwsRequestTag`). A generic class with subclasses is referenced by an interface of its public methods without parameters (`IPolicyStatement`, e.g. in `Policy.AddStatements`).

Go: the module `udondan.github.io/iam-floyd/go/iamfloyd` in `go/iamfloyd/` (not committed, except `go.mod`, the hand-written helpers `helpers.go` (`String`, `Strings`, `Number`, `Bool`) and the runtime in `internal/js/`). The core and `AwsManagedPolicy` go to the package `iamfloyd`, the collection to `collection`, the service classes (emitted by `lib/generator/emit/go.ts`) and `All` to `statement`. Inheritance becomes embedding of generic structs (`PolicyStatement[T]`, `type Ec2 struct{ iamfloyd.PolicyStatement[*Ec2] }`) with an `InitX` function per class, and the fluent methods return `T`. Parameters are pointers like in jsii (`*string`, `*[]*string`), optional ones are `nil`, union types `interface{}`. Static properties become constants (`Operator_STRING_EQUALS`), the classes with `toJSON` implement `MarshalJSON`. Like in C#, `PolicyStatement` is referenced by the interface `IPolicyStatement`. `bin/transpile.ts` runs `gofmt` on the output.

`test/transpile/` runs the scenarios against TypeScript (the baseline) and each language, and diffs the output: those of `scenarios.json`, which test the core, and those that `services.ts` builds from the model, which call every method of every service. Then it runs the examples of the docs (`examples/<name>/<name>.{py,java,cs,go}`) with the native package, as they are written, through `python/examples.py`, `java/Examples.java`, `dotnet/` and `go/` (`run.sh` writes `registry.go` with `registry.ts`, as Go cannot look up classes and constants by name), and compares the statements, the policy document or the list of policy documents they return to the `.result` files with `test/jsii/examples/compare.py --standalone`, which skips the `*.cdk` examples. Then it compares the AWS managed policies with those of TypeScript. Last, it runs the tests of the cases of the hand-written runtime the scenarios cannot reach (error messages, numbers that are not finite, lone surrogates): `python/runtime.py`, `java/com/udondan/iamFloyd/RuntimeTest.java`, `dotnet/Runtime.cs` and `go/iamfloyd/internal/js/js_test.go`.

The Python package is built with hatchling from `python/pyproject.toml`; `bin/transpile.ts` writes the version of package.json into `iam_floyd/_version.py`. It supports Python 3.10 and newer, and has no dependencies at runtime. CI builds it and tests the wheel with the oldest and the newest supported Python; for a release, the wheel and sdist go to PyPI as `iam-floyd` (trusted publishing, job `publish-iam-floyd-python`).

The Java package is built with Maven from `java/pom.xml` (`-Drevision=<version of package.json>`), with `--release 11`, into the Maven repository `dist/iam-floyd/java`. CI builds it with the newest Java LTS and tests the jar with Java 11 and the newest LTS; for a release, `bin/publish-maven dist/iam-floyd/java` publishes it to Maven Central as `com.udondan:iam-floyd` (job `publish-iam-floyd-java`).

The .NET package is built with `dotnet pack` from `dotnet/src/IAM.Floyd/IAM.Floyd.csproj` (`-p:Version=<version of package.json>`), for .NET 8, into `dist/iam-floyd/dotnet`. CI builds it with the newest .NET SDK and tests the package with .NET 8 and the newest .NET (`DOTNET_PACKAGES`, `DOTNET_FRAMEWORK`); for a release, it goes to NuGet as `IAM.Floyd` (trusted publishing, job `publish-iam-floyd-dotnet`).

The Go module is `go/iamfloyd`, with the LICENSE; CI zips it with `udondan/goproxy-gh-pages/pack` into `dist/iam-floyd/go`. It supports Go 1.21 and newer, and has no dependencies. CI tests the zip with Go 1.21 and the newest Go (`GO_MODULE`); for a release, the zip is attached to the GitHub release (job `publish-iam-floyd-go`) and served by the Go module proxy.

### Examples of the Docs

The examples, `examples/<name>/<name>.{ts,py,java,cs,go}` with the code shown between `doc-start` and `doc-end`, and the `.result`, the output of `iam-floyd`, are written for `iam-floyd`. `docs/source/extensions/example/variants.py` derives their code for `cdk-iam-floyd` by renaming: the imports, `iamfloyd.String()` → `jsii.String()` in Go, and the constants of `iam-floyd`, which are methods in jsii (`Operator.STRING_EQUALS` → `new Operator().stringEquals()`). Where the variants differ in more than names, like the SID, `examples/<name>/cdk/<name>.<ext>` has the code for `cdk-iam-floyd` (the TypeScript one is tested by `mise run test-typescript-cdk`, against `cdk/<name>.result` if its output differs from that of `iam-floyd`). The examples in `examples/<name>.cdk/` are for `cdk-iam-floyd` only. `variants.py` fails if the code of a variant has names of the other.

The docs show the examples with `.. example:: <name>` (`docs/source/extensions/example/`), per language the code of both variants, or once if it is the same. Content for one variant goes into `.. variant:: <iam-floyd|cdk-iam-floyd>`. The switch at the top of a page (`_static/js/variant.js`, `_static/css/variant.css`) shows the chosen variant, stored in `localStorage`; without JavaScript, both are shown.

### Policy Converter

The policy converter of the docs (`docs/source/policy-converter.rst`) converts an IAM policy to IAM Floyd code in TypeScript, JavaScript, Python, Java, C# and Go, for both variants. The conversion is in `docs/source/_static/js/converter.js` and its parts in `converter/`, without dependencies and without bundler, which run in the browser (as scripts, in the order of `policy-converter.rst`) and in Node.js; `policy-converter.js` is the UI. It knows the classes and actions from `docs/source/_static/policy-converter/services.json`, which `lib/generator/emit/converter.ts` writes from the model on `mise run emit` and `mise run generate` (committed, as Read the Docs builds the docs without Node.js).

`test/converter/cases.ts` converts the policies of `test/converter/policies/` and all AWS managed policies to JavaScript, runs the code against `lib/` and checks that the policy allows and denies the same as the input. Then it writes the code of the other languages as examples (`converter-<name>`) with their `.result` into a copy of `examples/`, which `test/transpile/run.sh` (Standalone) and `test/jsii/run.sh` (CDK) run with the other examples.

## Development Commands

Bun is the package manager. Node.js and Bun are pinned only in `mise.toml`; the workflows install them with `jdx/mise-action`. Node.js still runs the code, ts-node, jsii-pacmak, vitest and the CDK CLI (`bunx` runs a package's bin with Node.js), and npm is only used for `npm pack` and `npm publish` (`mise run package`, `mise run publish`, `bin/jsii-pack.ts`, `test/jsii/run.sh`) and for the lockfile Trivy scans. The root and `test/` have no lock file (`bun.lock` is ignored), as all dependencies have exact versions. `tooter/` has its own `bun.lock` and is installed with `bun install --frozen-lockfile`.

### Build

```bash
mise run emit            # emit lib/generated/policy-statements/ and lib/generated/index.ts from the model
mise run build           # emit + tsc --build --force tsconfig.main.json tsconfig.types.json
mise run package         # build + npm pack
mise run package-native  # transpile and build the native packages of iam-floyd into dist/iam-floyd/ (Python: uv build, Java: mvn, .NET: dotnet pack, Go: module zip); LANGUAGES=python limits the languages
mise run clean           # remove node_modules, *.js, *.d.ts
mise run install         # clean + bun install
```

### Code Generation

```bash
mise run generate        # scrape AWS docs into lib/generated/model/ and emit (25hr cache)
mise run generate-force  # NOCACHE=1 - ignores time-based cache
mise run index-managed-policies  # regenerate AWS managed policies index (needs AWS credentials)
mise run index-service-principals  # collect the service principals and check them with IAM (needs AWS credentials)
mise run cdk-refs        # match the resource types of the model with the CDK reference interfaces
mise run stats           # update the counts in README.md and docs from the model
mise run changelog       # print the changes of the managed policies and the model since the last tag
```

`bin/model-list <services|actions|resources|conditions|cdk-refs>` prints those lists from the model, and `bin/model-diff [ref]` prints the differences to a git ref (default `HEAD`).

### Testing

The runtime is tested integration-style: TypeScript examples are compiled, run, and their output is diffed against stored `.result` files, and the scenarios of `test/transpile/` run in every language. The generator (`lib/generator/`) and the scripts in `bin/*.ts` have unit tests with vitest in `test/unit/`, mirroring the source path (`lib/generator/model.ts` → `test/unit/model.test.ts`, a directory like `lib/generator/transpile/go/` → `test/unit/transpile/go.test.ts`, `bin/toot.ts` → `test/unit/bin/toot.test.ts`). `test/unit/helpers.ts` creates ts-morph source files in memory, for snippets of TypeScript for the transpilers. The unit tests don't write into the repository and don't use the network: writes, `fetch`, the AWS SDK and `child_process` are mocked.

```bash
mise run test-unit           # the unit tests (vitest, vitest.config.mts) with coverage into coverage/unit/lcov.info; bunx vitest run <file> runs single files
mise run test-typescript     # compile examples/ + diff against *.result files (standalone)
mise run clean-test-resources # delete the test policies (path /iam-floyd-test/) and buckets of test-typescript older than an hour
mise run test-typescript-cdk # after `mise run cdk`: same for the CDK examples (examples/**/*.cdk.ts)
mise run cdk-test            # CDK test: real deploy + destroy via AWS CDK
mise run cdk-all             # cdk + install + build + cdk-test
mise run test-jsii           # test the packages of `mise run package-jsii` against TypeScript; LANGUAGES=python limits the languages
mise run test-transpile      # transpile, compare the scenarios of test/transpile/ with TypeScript and run the examples; PYTHON_WHEEL=<wheel>, JAVA_JAR=<jar>, DOTNET_PACKAGES=<dir of the nupkg> and GO_MODULE=<zip> test the built packages
```

### Coverage

```bash
mise run coverage            # test-typescript, the scenarios of test/transpile/ and the policy converter with coverage (c8, .c8rc.json) into coverage/lcov.info
mise run coverage-cdk        # after `mise run cdk`: test-typescript-cdk, test/cdk-variant/ and the policy converter with coverage (.c8rc.cdk.json) into coverage/cdk/lcov.info
mise run coverage-native     # test-transpile against the transpiled sources (COVERAGE=1) with the coverage of the hand-written runtime into coverage/native/; LANGUAGES=python limits the languages
```

Counted are `lib/shared`, `lib/collection` and `docs/source/_static/js/converter.js` with `converter/` (by `mise run coverage` and `mise run coverage-cdk`), `lib/generator` and `bin/*.ts` (by `mise run test-unit`), the hand-written runtime of the native packages (by `mise run coverage-native`: `python/iam_floyd/__init__.py` and `_js.py` with coverage.py, `Js.java` and `Json.java` with JaCoCo, `Js.cs` and `Json.cs` with coverlet, `go/iamfloyd/helpers.go` and `internal/js/` with `go build -cover`), not `lib/generated` (the service classes all follow one pattern, and `test/transpile/services.ts` calls every method of every service). The `*.CDK.ts` and `*-CDK.ts` files are counted in the CDK variant only: `bin/coverage-cdk-lcov.ts` writes the coverage of a swapped file to its `*.CDK.ts` and maps the lines of all files to those of the committed files (in HEAD). `IAM_FLOYD_SKIP_DEPLOY=1` skips the deployment of the policies of the examples, which needs AWS credentials. The tools of `mise run coverage-native` are pinned for Renovate: coverage.py in `test/transpile/python/requirements.txt`, JaCoCo in `test/transpile/java/pom.xml` and coverlet in `.config/dotnet-tools.json`.

In CI, `test-iam-floyd` and `test-cdk-iam-floyd` upload the reports to Codecov (OIDC, flags `typescript`, `unit` and `cdk`), and `coverage-native` one per language (flags `python`, `java`, `dotnet` and `go`), also on push to main, without the AWS tests, so that pull requests are compared to main. `codecov.yml` waits for all uploads and requires 100% of the project and of the changed lines; the job `coverage` waits for the checks of Codecov and is part of `required`. Since that job passes with a warning when Codecov doesn't report, `mise run test-unit` also fails below 100% itself (`thresholds` in `vitest.config.mts`). Close gaps preferably with scenarios in `test/transpile/scenarios.json`, which test all languages, and remove dead code rather than ignoring it.

**Run a single example test manually:**

```bash
# 1. Compile a single example
bunx tsc -p tsconfig.test-iam-floyd.json

# 2. Run and compare output
node examples/allow/allow.js > /tmp/out.txt
diff /tmp/out.txt examples/allow/allow.result
```

**Regenerate expected results** (after intentional changes):

```bash
mise run regenerate-code-example-results
```

### Linting

```bash
mise run lint            # emit + bin/lint: all linters (qlty included, locally), must pass in CI
mise run lint-fix        # emit + bin/lint --fix: fixes what can be fixed
mise run lint-cdk        # after `mise run cdk`: eslint and oxlint on the CDK variant
qlty check --all         # the qlty plugins only; --filter <plugin> runs one, `qlty fmt --all` formats
```

qlty (`.qlty/qlty.toml`) runs most linters, in the job `qlty` of `test.yml` (part of `required`) and in the pre-commit hook:

| Plugin                              | Files                                                                            |
| ----------------------------------- | -------------------------------------------------------------------------------- |
| oxc (`.oxlintrc.json`)              | TypeScript and JavaScript, type-aware; version of `oxlint` in `package.json`     |
| prettier (`.prettierrc`)            | everything prettier knows, except `.prettierignore`; version from `package.json` |
| markdownlint (`.markdownlint.json`) | Markdown, except `CHANGELOG.md`                                                  |
| yamllint (`.yamllint.yaml`)         | YAML                                                                             |
| actionlint, zizmor                  | GitHub workflows (zizmor also the actions)                                       |
| shellcheck, shfmt                   | shell scripts: `*.sh` and `bin/*` (`[file_types.shell]`), shfmt with tabs        |
| ruff (`ruff.toml`)                  | Python, with `ruff format` except `examples/`                                    |
| golangci-lint                       | the hand-written Go module `go/iamfloyd/`                                        |
| bandit, radarlint, gitleaks         | Python, Java, Go and secrets                                                     |

`bin/lint` runs what qlty has no plugin for, and locally also `qlty check --all`:

| Linter                       | Files                                                     |
| ---------------------------- | --------------------------------------------------------- |
| eslint (`eslint.config.mjs`) | only `@typescript-eslint/naming-convention` in TypeScript |
| exact versions               | the dependencies of all `package.json` files              |
| doc8                         | reStructuredText in `docs/source` (`doc8.ini`)            |
| gofmt                        | Go (all tracked `.go` files, formatting only)             |
| dotnet format whitespace     | C# in `examples/`, `test/` and the runtime of `dotnet/`   |
| checkstyle (Google style)    | Java in `examples/` and `test/jsii/` (`lint/pom.xml`)     |

All rules of the former ESLint config are in `.oxlintrc.json`, except the naming convention, which oxlint has no rule for (<https://github.com/udondan/iam-floyd/issues/2519>). oxlint needs the dependencies and the emitted service classes (`mise run emit`) for the types, so run those before `qlty check --all`. The files that import `cdk-iam-floyd` (`cdkFiles` in the override of `.oxlintrc.json`) are linted without the type-aware rules in the standalone variant. In the CDK variant, `bin/lint-cdk` drops that override and lints with `tsconfig.lint-cdk.json`, which resolves `cdk-iam-floyd` to `lib/`; prettier is not run there because `mkcdk` writes unformatted code.

The versions of the linters are pinned, so Renovate updates them: npm packages in `package.json`, doc8 in `lint/requirements.txt` (run with `uv`) and checkstyle in `lint/pom.xml`; the qlty plugins are not pinned, except oxlint and prettier, which take their version from `package.json`. Locally, linters whose runtime (uv, Go, .NET, Maven) is missing are skipped; in CI they fail.

qlty also checks the code smells (complexity of functions and files, many returns, nesting, duplicated code) with its default limits. Locally: `qlty smells --all` (no network). Restructure code with smells rather than raising the limits. Intended findings are excluded narrowly in `qlty.toml`, whole plugins per path with `[[exclude]]`, single rules with `[[triage]]`, each with a comment why. qlty doesn't scan the dependencies (no osv-scanner, which fails pull requests even over advisories without a fixed version): vulnerable dependencies are Dependabot alerts, which never block a pull request, and Trivy (`trivy.yml`). GitHub's dependency graph doesn't read `bun.lock`, so `dependency-submission.yml` submits the packages locked in `tooter/bun.lock`.

### CDK Variant

```bash
mise run cdk             # transforms codebase to CDK variant (modifies lib/shared, lib/generated, package.json)
mise run uncdk           # reverts via git stash (lib/generated/aws-managed-policies, lib/shared, package.json) and re-emits
mise run package-jsii    # after `mise run cdk`: build, write .jsii and run jsii-pacmak into dist/; LANGUAGES=python limits the languages
```

## Fixing AWS Documentation Errors (`lib/generator/fixes.ts`)

The generator scrapes live AWS docs, which sometimes contain errors or inconsistencies. `fixes.ts` is the central place to patch these before code is generated. **When the generator produces wrong output, add a fix here rather than editing generated files.**

### `fixes` object (keyed by URL slug)

Each top-level key is the URL slug of a service's IAM docs page (e.g. `ec2`, `ssm`, `'neptune-db'`). Supported sub-keys:

| Sub-key                              | Effect                                                                                                                                                                          |
| ------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `ignore: true`                       | Skip generating this service entirely (used for EOL services)                                                                                                                   |
| `name: 'slug'`                       | Override the generated filename and class name (needed when the same service prefix spans multiple doc pages, e.g. `pinpointemailservice` → `ses-pinpoint`)                     |
| `service: 'prefix'`                  | Override the IAM service prefix used in the generated code                                                                                                                      |
| `resourceTypes.<name>.arn`           | Replace the ARN template for a resource type with a corrected one                                                                                                               |
| `conditions.<key>.key`               | Rewrite the condition key string (used when docs have a concrete example key like `RequestTag/tag-key` instead of the parametric form `RequestTag/${TagKey}`)                   |
| `conditions.<key>.methodName`        | Override the generated `ifXxx()` method name for a condition                                                                                                                    |
| `conditions.<key>.operator.type`     | Override the inferred operator type (e.g. force `date` instead of `string`)                                                                                                     |
| `conditions.<key>.operator.override` | Set `typeOverride` on the condition (used for custom operator generation)                                                                                                       |
| `cdkModule: 'module'`                | Module of `aws-cdk-lib/interfaces` with the reference interfaces of the service, if its name differs from the service prefix (e.g. `aws_stepfunctions` for `states`)            |
| `resourceTypes.<name>.cdkRef`        | Set the reference interface the `on*()` method accepts in the CDK variant (`{ interface, arn }` or `{ interface, id }`), or `false` for none, when the automatic match is wrong |

### Exported fixer functions

- **`conditionFixer(service, condition)`** — Normalises condition types (`ArrayOfString` → `string`, `long` → `numeric`, etc.) and applies any key/operator overrides from `fixes`. Logs yellow `[L1/L2 fix …]` messages to stdout.
- **`conditionKeyFixer(service, key)`** — Rewrites a raw condition key string using any `conditions.<key>.key` override defined in `fixes`.
- **`arnFixer(service, resource, arn)`** — Applies a cascade of ARN normalisation rules:
  1. Uppercases the first letter of every `${placeholder}` (L1)
  2. Replaces trailing `*` wildcards with `${ResourceName}` (L2)
  3. Deduplicates repeated placeholder names by appending a counter (L2, Rekognition workaround)
  4. Applies the hard-coded ARN override from `fixes` if present (L3)
     After fixing, validates the result against the canonical ARN regex and warns if it doesn't match (with a known-good exception list).
- **`serviceFixer(service)`** — Rewrites the IAM service prefix if a `service` override is defined in `fixes`.

### How to add a fix

1. Find the service's URL slug from its IAM docs URL (e.g. `https://…/list_amazons3.html` → slug is `s3`).
2. Add an entry to the `fixes` object in `lib/generator/fixes.ts`.
3. Run `mise run generate-force` to regenerate with the fix applied.

## Code Style

### Formatting (Prettier)

- **Indentation**: 2 spaces (tabs only in Go, per `.editorconfig`)
- **Quotes**: Single quotes in TypeScript/JS; double quotes in YAML/JSON
- **Trailing newline**: Required on all files
- **No trailing whitespace**
- Line endings: LF (`\n`)

Run `mise run lint` to check; Prettier runs as qlty plugin. `.editorconfig` sets 4 spaces for Python and C#, and tabs for Go. Shell scripts are formatted by shfmt with tabs, which ignores `.editorconfig`.

### TypeScript

Strict settings enforced in `tsconfig.json`:

```text
strict: true
noImplicitAny: true
strictNullChecks: true
strictPropertyInitialization: true
noUnusedLocals: true
noUnusedParameters: true
noImplicitReturns: true
target: ES2020, module: CommonJS
```

- **No `any`**: Prefer explicit types or generics.
- **Unused vars**: Prefix with `_` to suppress (`argsIgnorePattern: ^_`).
- **Naming conventions**: Enforced via `@typescript-eslint/naming-convention` (the only rule that stays in ESLint). Use `camelCase` for variables/functions, `PascalCase` for classes/interfaces.
- **Template literals**: Prefer `` `${x}` `` over `'a' + x` (`prefer-template: error` in `.oxlintrc.json` in `.oxlintrc.json`).
- **Deprecated APIs**: `typescript/no-deprecated` rule of oxlint is set to `error` — do not use deprecated APIs.
- **No `require()`**: Use ES `import`/`export`.

### Imports

- Use named imports where possible: `import { Foo } from './foo'`
- Relative imports within `lib/`; absolute for `node_modules`
- `lib/generated/` is excluded from ESLint and oxlint entirely

### Fluent Interface Pattern

All service classes return `this` to allow chaining:

```typescript
new Statement.S3()
  .allow()
  .toGetObject()
  .on('arn:aws:s3:::my-bucket/*')
  .ifAwsSourceVpc('vpc-123');
```

### JSDoc

- All public methods in generated files have JSDoc with Access Level, conditions, resources, and an AWS docs URL
- In `lib/shared/`, document non-obvious public methods and parameters

## Generated Code Conventions

- `export class ServiceName extends PolicyStatement`
- Action methods: `toXxx()` — e.g., `toGetObject()`, `toListBuckets()`
- Resource methods: `onXxx()` — e.g., `onBucket()`, `onObject()`
- Condition methods: `ifXxx()` — e.g., `ifAwsSourceIp()`, `ifS3Prefix()`
- All methods return `this` for chaining

## TypeScript Compilation

- `tsconfig.json` - Dev/generation (includes all files, uses SWC via `ts-node`)
- `tsconfig.main.json` - Production build of the `.js` files, without comments and source maps (excludes `bin/`, `lib/generator/`, `test/`, CDK files)
- `tsconfig.types.json` - Production build of the `.d.ts` files, with JSDoc
- `tsconfig.test-iam-floyd.json` - Compiles `examples/` excluding `.cdk.ts`
- `tsconfig.test-cdk-iam-floyd.json` - Compiles `examples/**/*.cdk.ts`

SWC is used for faster transpilation: `"ts-node": { "swc": true }` in `tsconfig.json`.

## CI Workflows (`.github/workflows/`)

- `generate.yml` - Weekly on Sunday: scrapes AWS docs, opens a `feat:` PR with `automerge` label if the model changed
- `index-managed-policies.yml` - Weekly on Sunday: updates managed policies and service principals, opens a `feat:` PR with `automerge` label
- `release-please.yml` - On push to main: release-please maintains the release PR (version in `package.json` and `docs/source/conf.py`, `CHANGELOG.md`). After each run, `bin/changelog-add-iam-changes` adds the changes of the managed policies and the model since the last release to the new changelog entry of the PR. Merging the PR creates the tag and a draft release, and starts `publish.yml` with the tag
- `automerge-schedule.yml` - Weekly on Monday: enables auto-merge on the release PR
- `test.yml` - On PR: `mise run install lint` (job `lint`), `mise run install coverage test-unit` + `mise run lint-cdk` + `mise run coverage-cdk` + CDK deploy test + `mise run build test-typescript-cdk` with the minimum aws-cdk-lib of `lib/generated/cdk-refs.json` + `mise run package-jsii test-jsii` per language + `mise run package-native test-transpile` against the built Python, Java, .NET and Go packages + `mise run coverage-native` per language. The tests start only after `lint` passed, and on PR only if the job `changes` (`dorny/paths-filter`) found a changed code or build file; when the code or the packages start depending on another file, add it to that filter, or the tests silently skip. Every job except `required` waits for `boarding-gate` (job name `Queue`) and fails in its first step if the gate failed; the gate is skipped for forks and on push to main. The coverage goes to Codecov, the job `coverage` waits for its checks. The job `required` is the check the ruleset requires. On push to main: `lint`, `coverage`, `test-unit`, `coverage-cdk` and `coverage-native` without AWS, for the coverage of main
- `codeql.yml` - Called by `test.yml` (job `codeql`) and weekly: CodeQL, one analysis per language (actions, C#, Go, Java/Kotlin, JavaScript/TypeScript, Python), each only when its `codeql-<language>` filter of the job `changes` matches. `.github/scripts/check-codeql-results.sh` fails an analysis on an open alert of severity `error` or of security severity high or above, and the job `required` fails when `codeql` failed; a skipped analysis passes. Fix such an alert, or dismiss a false positive on GitHub with its reason (for example "used in tests"): a dismissed alert no longer blocks
- `publish.yml` - Started by `release-please.yml` with a tag: builds the packages from the tag without testing them again, publishes to npm, PyPI, NuGet, Maven Central and the Go module proxy on GitHub Pages, sets the notes of the release from `CHANGELOG.md` and publishes the release. Trusted publishing on npm, PyPI and NuGet is configured for this file
- `.github/actions/package-iam-floyd`, `.github/actions/package-cdk-iam-floyd` - The setup and build steps of the native and the jsii packages, shared by `test.yml` and `publish.yml`. They are referenced with `$/` (from the commit of the workflow, not the checked-out tag), which actionlint doesn't support yet (`.github/actionlint.yaml` ignores the error)
- `automerge.yml` - Auto-merges PRs labeled `automerge` after tests pass
- `test-docs.yml` - Builds Sphinx docs on `docs/**` changes
- `test.yml`, job `qlty` - On PR and push to main: `qlty check --all`, and `qlty smells`, on PR only the smells the pull request adds (`--upstream origin/main`), which fail the job. Part of `required`
- `trivy.yml` - On PR and push to main: Trivy scans the dependencies (npm with dev dependencies, lockfile written by `npm install --package-lock-only`), secrets and misconfigurations (`trivy.yaml`), uploads the results to code scanning and fails on HIGH/CRITICAL findings with a fix. Findings that can't be fixed yet go to `.trivyignore`, with an expiry date
- `dependency-submission.yml` - On push to main when `tooter/bun.lock` or `tooter/package.json` changed: submits the packages locked in `tooter/bun.lock` to the dependency graph, which doesn't read `bun.lock`, so Dependabot alerts on vulnerable transitive dependencies too
