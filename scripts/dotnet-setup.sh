#!/usr/bin/env bash
# The logic of p6m-actions/dotnet-setup, one phase per invocation:
#
#   dotnet-setup.sh cache-dir | restore | version
#
# action.yml runs each phase as its own step, after actions/setup-dotnet has installed the SDK.
# The phases read no inputs; the inputs that choose the SDK and the cache go to the delegated
# actions. Outputs go to $GITHUB_OUTPUT. The specification is docs/design/setup.md.
set -euo pipefail
# A fixed collation, so restore order is the same on every runner.
export LC_ALL=C

output="${GITHUB_OUTPUT:-/dev/null}"
phase="${1:-}"

case "$phase" in
  cache-dir)
    # Where NuGet keeps its global packages, which actions/cache saves and restores. `dotnet nuget
    # locals` prints "global-packages: PATH"; everything after the label is the path, spaces and all.
    dir=""
    if command -v dotnet >/dev/null 2>&1; then
      dir=$(dotnet nuget locals global-packages --list | sed -n 's/^global-packages: *//p' | head -n 1)
    fi
    dir="${dir:-$HOME/.nuget/packages}"
    echo "dir=$dir" >> "$output"
    echo "nuget-cache-dir=$dir" >> "$output"
    echo "NuGet cache directory: $dir"
    ;;

  restore)
    # Restore what's there, naming each target: a bare `dotnet restore` fails when the repository
    # root holds no project or solution, or more than one. Solutions at the root win; without one,
    # every project file in the repository is restored, outside bin/ and obj/.
    targets=()
    while IFS= read -r -d '' f; do targets+=("$f"); done \
      < <(find . -maxdepth 1 -type f \( -name '*.sln' -o -name '*.slnx' \) -print0 | sort -z)
    # `dotnet sln migrate` leaves App.sln beside the new App.slnx while a repository moves over.
    # They are one solution: restore the .sln alone, since SDKs before 9.0.200 can't read .slnx.
    kept=()
    for f in ${targets[@]+"${targets[@]}"}; do
      if [[ "$f" == *.slnx ]] && [ -f "${f%.slnx}.sln" ]; then
        echo "Skipping $f: ${f%.slnx}.sln is the same solution"
        continue
      fi
      kept+=("$f")
    done
    targets=(${kept[@]+"${kept[@]}"})
    kind="solution"
    if [ "${#targets[@]}" -eq 0 ]; then
      kind="project"
      while IFS= read -r -d '' f; do targets+=("$f"); done \
        < <(find . \( -name bin -o -name obj -o -name .git \) -prune -o -type f \
              \( -name '*.csproj' -o -name '*.fsproj' -o -name '*.vbproj' \) -print0 | sort -z)
    fi
    if [ "${#targets[@]}" -eq 0 ]; then
      echo "No .NET solution or project files found, skipping restore"
      exit 0
    fi
    for target in "${targets[@]}"; do
      echo "Restoring $kind $target..."
      dotnet restore "$target"
    done
    ;;

  version)
    version=$(dotnet --version)
    echo "dotnet-version=$version" >> "$output"
    echo "Installed .NET SDK: $version"
    ;;

  *)
    echo "usage: dotnet-setup.sh cache-dir|restore|version" >&2
    exit 2
    ;;
esac
