# Repository Guidelines

## Project Structure

This repository is at its initial commit. The root contains a `.gitignore` for local environment files, Terraform artifacts, Node dependencies, and private keys. Source code, tests, and assets do not yet have established locations. When adding the first module, document its entry point, test location, and any assets it needs in the root README.

## Build, Test, and Development

The build, local development, and test workflows are still to be established. When introducing tooling, add the commands contributors need to install dependencies, run the project locally, and verify changes. Include any prerequisites in the README. For documentation-only changes, run `git diff --check` for tracked edits and preview the Markdown to verify headings, lists, and links.

## Coding Style and Testing

Follow the formatting and naming conventions of the language and tooling introduced with each module. If you add a formatter, linter, or test runner, document how to run it from the repository root. The first runnable module should include a check that exercises its normal entry point. Use test names that describe the behavior being verified. The repository has yet to adopt a test framework or coverage threshold.

## Commits and Pull Requests

Git history starts with `Initial commit`. Use a short, descriptive subject that identifies the change. In pull requests, summarize what changed and how you verified it. Link a related issue when available and include screenshots for visible changes.

## Local Configuration

Keep `.env` files, Terraform state and variable files, and private keys local. Use placeholders in any checked-in configuration examples. Before committing infrastructure or configuration changes, review `git diff --cached --name-only` for accidentally staged local files.

## Kubernetes

When working with Kubernetes manifests, Helm charts, or Kustomize overlays, follow the workflow in `.kubernetes-skill/SKILL.md`.
Load references from `.kubernetes-skill/references/` as needed.