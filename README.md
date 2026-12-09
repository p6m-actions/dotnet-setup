# .NET Setup

![Latest Release](https://img.shields.io/github/v/release/p6m-actions/dotnet-setup?style=flat-square&label=Latest%20Release&color=blue)

## Description

A GitHub Action that sets up the .NET SDK with intelligent caching for faster builds. This action wraps the official `actions/setup-dotnet` with additional NuGet package caching and dependency restoration capabilities.

## Usage

```yaml
- name: Setup .NET
  uses: p6m-actions/dotnet-setup@v1
  with:
    dotnet-version: '8.0.x'
```

## Inputs

| Name | Description | Required | Default |
|------|-------------|----------|---------|
| `dotnet-version` | .NET SDK version to install | No | `8.0.x` |
| `global-json-file` | Path to global.json file to read version from | No | |
| `cache` | Enable NuGet package caching | No | `true` |
| `install-dependencies` | Restore NuGet packages after setup: each solution (`.sln`, `.slnx`) at the repository root, or, without one, each project file in the repository | No | `true` |

## Outputs

| Name | Description |
|------|-------------|
| `dotnet-version` | The installed .NET SDK version |
| `cache-hit` | Whether the NuGet cache was hit |
| `nuget-cache-dir` | Path to the NuGet cache directory |

## Examples

### Basic Setup

```yaml
steps:
  - uses: actions/checkout@v5
  - name: Setup .NET
    uses: p6m-actions/dotnet-setup@v1
    with:
      dotnet-version: '8.0.x'
  - name: Build
    run: dotnet build
```

### With Global.json

```yaml
steps:
  - uses: actions/checkout@v5
  - name: Setup .NET
    uses: p6m-actions/dotnet-setup@v1
    with:
      global-json-file: global.json
  - name: Build
    run: dotnet build
```

### Multiple Versions

```yaml
strategy:
  matrix:
    dotnet-version: ['6.0.x', '7.0.x', '8.0.x']
steps:
  - uses: actions/checkout@v5
  - name: Setup .NET ${{ matrix.dotnet-version }}
    uses: p6m-actions/dotnet-setup@v1
    with:
      dotnet-version: ${{ matrix.dotnet-version }}
  - name: Test
    run: dotnet test
```

### Disable Caching

```yaml
steps:
  - uses: actions/checkout@v5
  - name: Setup .NET
    uses: p6m-actions/dotnet-setup@v1
    with:
      dotnet-version: '8.0.x'
      cache: false
  - name: Build
    run: dotnet build
```

### Skip Dependency Restoration

```yaml
steps:
  - uses: actions/checkout@v5
  - name: Setup .NET
    uses: p6m-actions/dotnet-setup@v1
    with:
      dotnet-version: '8.0.x'
      install-dependencies: false
  - name: Custom restore
    run: dotnet restore --verbosity detailed
  - name: Build
    run: dotnet build --no-restore
```

## Design

What the action does after the SDK is installed is specified in [Setup](docs/design/setup.md):
the NuGet cache directory, what it restores, and the version it reports. Where this README and the
design document disagree, the design document is the specification.

## Development

The action's bash steps run `scripts/dotnet-setup.sh`, one phase per step;
`actions/setup-dotnet` and `actions/cache` are delegated. The proofs in `proofs/` run the script
with a fake `dotnet` on `PATH`, using [Prova](https://github.com/prova-rs/prova), so nothing is
installed or restored.

Each normative statement in the design document carries a `<!-- claim: id -->` anchor, and each
proof names the claims it proves with `covers`. The design documents are declared as Prova's spec
source in `.prova/prova.toml`, which links the documents, the claims, and the proofs into one chain.

From the repository root, use the following commands:

- Run the proofs: `prova`
- List claims that no proof covers: `prova owed`
- List proofs that no claim backs: `prova specs backfill`

When you change the action's behavior, update the design document first, then the proof that
covers the claim, then the script. The `Proofs` workflow runs the proofs on every pull request.
