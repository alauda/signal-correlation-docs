# signal-correlation-docs

Documentation for Alauda Container Platform Signal Correlation

## Documentation Dependencies

- Ensure that [Node.js](https://nodejs.org/en/) and [npm](https://www.npmjs.com/) are installed locally
- Use `yarn` to install dependencies

```bash
$ yarn install
```

- It's recommended to use [Visual Studio Code](https://code.visualstudio.com/) editor and install the [MDX](https://marketplace.visualstudio.com/items?itemName=unifiedjs.vscode-mdx) extension for document writing

## Documentation Quick Start

- `yarn dev`: Start the local development server, file modifications will update in real-time. (**Note:** Left navigation bar related modifications require restarting the service)
- `yarn build`: Build production environment code, static files will be generated in the `dist` directory after build completion
- `yarn serve`: Preview the built static files locally

## TODO

- Deploy Alauda Hyperflux in the automated tests, and add runme tests for `docs/en/using/integrating-with-hyperflux.mdx` and `docs/en/using/using-in-the-ai-assistant.mdx`. The automated tests in [docs-runme-tests](https://code.alauda.io/service-mesh/docs-runme-tests) do not cover them yet.

## Documentation Updates

Keep `-r0` in build examples. A change to the build suffix alone requires no documentation update.

When a new version of the Signal Correlation Operator is released, compare the following content with the [signal-correlation-operator](https://github.com/alauda/signal-correlation-operator) repository and update it:

| Content | Location in this repository | Source |
| --- | --- | --- |
| Generated Alauda Hyperflux MCP ConfigMap | `docs/en/using/integrating-with-hyperflux.mdx` | `serversYAML` in `internal/controller/resources.go` |
| `SignalCorrelation` CRD | `docs/shared/crds/` | `config/crd/bases/` |
| MCP tool table | `docs/en/using/integrating-with-hyperflux.mdx` | MCP tools of the bundled korrel8r |
| Version numbers | `docs/en/about/release-notes/` | Operator and korrel8r release versions |
