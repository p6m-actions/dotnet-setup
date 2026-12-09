# Setup

This document specifies what `dotnet-setup` does after the SDK is installed: where it finds the
NuGet cache, what it restores, and the version it reports. The logic is `scripts/dotnet-setup.sh`,
one phase per bash step of `action.yml`.

Each normative statement carries a `<!-- claim: id -->` anchor, proven by the proofs in
`proofs/setup.prova.lua`. The proofs run the script with a fake `dotnet` on `PATH` that records
every command and answers as the SDK would.

Two steps are delegated and not proven here: `actions/setup-dotnet` installs the SDK chosen by
`dotnet-version` or `global-json-file`, and `actions/cache` saves and restores the NuGet cache when
`cache` is `true`. The proofs pin down the cache directory that step is handed.

## The steps

<!-- claim: steps-wired -->
`action.yml` installs the SDK, finds the NuGet cache directory, caches it when `cache` is `true`,
restores when `install-dependencies` is `true`, and reports the installed version. The cache step
caches the directory the cache-directory step found. No input is interpolated into a bash step.

## The NuGet cache directory

<!-- claim: cache-dir-from-nuget -->
The `nuget-cache-dir` output is the global-packages directory that
`dotnet nuget locals global-packages --list` reports, in full, including any spaces in the path.

<!-- claim: cache-dir-fallback -->
When `dotnet` isn't on `PATH`, `nuget-cache-dir` is `$HOME/.nuget/packages`.

## Restore

<!-- claim: restore-root-solutions -->
When the repository root holds solution files (`.sln` or `.slnx`), the action runs
`dotnet restore` once for each of them, naming it.

<!-- claim: restore-sln-slnx-pair -->
When the root holds a `.sln` and a `.slnx` with the same base name, as `dotnet sln migrate` leaves
them while a repository moves to `.slnx`, the action restores the `.sln` alone. They describe one
solution, and SDKs before 9.0.200 can't restore a `.slnx`.

<!-- claim: restore-projects -->
When the root holds no solution, the action runs `dotnet restore` once for each project file
(`.csproj`, `.fsproj` or `.vbproj`) anywhere in the repository, naming it, and skips anything under
`bin/` or `obj/`.

Before these rules, the action ran a bare `dotnet restore` at the root. That failed whenever the
root held more than one solution, or held no solution and no project, because the projects lived
in subdirectories.

<!-- claim: restore-nothing -->
When the repository holds no solution or project file, the action restores nothing and succeeds.

<!-- claim: restore-failure-fails -->
When a restore fails, the step fails.

## The version

<!-- claim: version-output -->
The `dotnet-version` output is what `dotnet --version` prints after setup.
