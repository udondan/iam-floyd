# Security

## Reporting a vulnerability

Please report vulnerabilities privately through [GitHub security advisories](https://github.com/udondan/iam-floyd/security/advisories/new), not in a public issue.

## Scope

IAM Floyd is a library that builds IAM policy statements and policy documents in memory and returns them as JSON. At runtime it reads no files, opens no network connections, runs no commands and uses no AWS credentials. The standalone packages (`iam-floyd` on npm, PyPI, NuGet, Maven Central and the Go module) have no runtime dependencies. `cdk-iam-floyd` has `aws-cdk-lib` and `constructs` as peer dependencies.

IAM Floyd does not check what a policy allows. A statement that is too broad is a mistake in the code that uses it, not a vulnerability of the library. A wrong action, resource ARN or condition key in the generated code is a bug: please open an issue.

The policy converter of the documentation runs in the browser. It loads the list of services and the AWS managed policies from the documentation site and does not send the policy you enter anywhere.

The code generator and some tests talk to AWS, but they are not part of the packages:

- `mise run generate` downloads the service authorization reference from the AWS documentation.
- `mise run index-managed-policies` reads the AWS managed policies with the IAM API, and `mise run index-service-principals` creates and deletes a test role to check service principals. Both need AWS credentials.
- `mise run test-typescript`, `mise run coverage` and `mise run cdk-test` create and delete IAM policies, S3 buckets and a CloudFormation stack in the AWS account of the credentials in the environment.
