// ESLint only checks the naming convention, which oxlint has no rule for (see
// https://github.com/udondan/iam-floyd/issues/2519). All other rules are in .oxlintrc.json, which
// qlty runs. The rule needs no type information, so this is the same in the CDK variant.
import { defineConfig } from 'eslint/config';
import tseslint from 'typescript-eslint';

export default defineConfig(
  {
    ignores: [
      '**/node_modules/',
      '**/cdk.out/',
      '**/*.d.ts',
      'lib/**/*.js',
      'bin/**/*.js',
      'examples/**/*.js',
      'helper/**/*.js',
      'test/**/*.js',
      'tooter/**/*.js',
      'lib/generated/',
      'dist/',
      'java/target/',
      'docs/build/',
    ],
  },
  {
    files: ['**/*.ts'],
    languageOptions: { parser: tseslint.parser },
    linterOptions: { reportUnusedDisableDirectives: 'off' },
    plugins: { '@typescript-eslint': tseslint.plugin },
    rules: {
      '@typescript-eslint/naming-convention': [
        'error',
        {
          selector: 'default',
          format: ['camelCase'],
          leadingUnderscore: 'allow',
        },
        { selector: 'import', format: ['camelCase', 'PascalCase'] },
        {
          selector: 'variable',
          modifiers: ['const'],
          format: ['camelCase', 'PascalCase', 'UPPER_CASE'],
          leadingUnderscore: 'allow',
        },
        { selector: 'typeLike', format: ['PascalCase'] },
        { selector: 'enumMember', format: ['camelCase', 'PascalCase'] },
        // Keys of objects are given by the format, like IAM policies or AWS APIs
        { selector: 'objectLiteralProperty', format: null },
        { selector: 'typeProperty', format: null },
      ],
    },
  },
);
