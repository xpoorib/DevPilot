# Supported tools

This page is generated from the manifests in `assets/manifests/tools/`. If a row and a manifest disagree, the manifest is the source of truth (and `python3 scripts/validate_manifests.py` is the check that catches it).

Catalogue: **65 tools**, **58 with an install provider**, plus 25 framework definitions.

**Legend** — Detect: the tool is discovered on this machine. Providers: where an installation can come from. *detect only* means DevPilot shows the tool but has no official installer for it and says so.

## Languages (22)

| Tool | Id | Detect | Providers | Verify |
| --- | --- | --- | --- | --- |
| C | `c` | yes | winget, choco | yes |
| C# | `csharp` | yes | — (detect only) | yes |
| C++ | `cpp` | yes | winget, choco | yes |
| Dart | `dart` | yes | winget, choco, scoop | yes |
| Elixir | `elixir` | yes | winget, choco | yes |
| Go | `go` | yes | winget, choco, scoop | yes |
| Haskell | `haskell` | yes | choco, winget | yes |
| Java | `java` | yes | winget, choco, scoop | yes |
| JavaScript | `javascript` | yes | — (detect only) | yes |
| Julia | `julia` | yes | winget, choco | yes |
| Kotlin | `kotlin` | yes | winget, choco, scoop | yes |
| Lua | `lua` | yes | winget, choco | yes |
| Perl | `perl` | yes | winget, choco | yes |
| PHP | `php` | yes | winget, choco, scoop | yes |
| Python | `python` | yes | winget, choco, scoop | yes |
| R | `r_language` | yes | winget, choco | yes |
| Ruby | `ruby` | yes | winget, choco, scoop | yes |
| Rust | `rust` | yes | winget, choco | yes |
| Scala | `scala` | yes | winget, choco | yes |
| Swift | `swift` | yes | winget | yes |
| TypeScript | `typescript` | yes | — (detect only) | yes |
| Zig | `zig` | yes | winget, scoop | yes |

## SDKs

| Tool | Id | Detect | Providers | Verify |
| --- | --- | --- | --- | --- |
| .NET SDK | `dotnet_sdk` | yes | winget, choco | yes |
| Android SDK | `android_sdk` | yes | winget, choco | yes |
| Dart SDK | `dart_sdk` | yes | winget, choco | yes |
| Flutter SDK | `flutter_sdk` | yes | winget, choco | yes |
| Go SDK | `go_sdk` | yes | winget, scoop | yes |
| Java JDK | `java_jdk` | yes | winget, choco | yes |
| Rust Toolchain | `rust_toolchain` | yes | winget, choco | yes |
| Windows SDK | `windows_sdk` | yes | winget | — |

## Runtimes

| Tool | Id | Detect | Providers | Verify |
| --- | --- | --- | --- | --- |
| Node.js | `nodejs` | yes | winget, choco, scoop, archive | yes |
| PHP Runtime | `php_runtime` | yes | winget, scoop | yes |
| Python Runtime | `python_runtime` | yes | winget, choco | yes |

## Package managers

| Tool | Id | Detect | Providers | Verify |
| --- | --- | --- | --- | --- |
| Apache Maven | `maven` | yes | winget, choco, scoop | yes |
| Bundler | `bundler` | yes | — (detect only) | yes |
| Cargo | `cargo` | yes | winget | yes |
| Chocolatey | `chocolatey` | yes | winget | yes |
| Composer | `composer` | yes | winget, choco | yes |
| Gradle | `gradle` | yes | winget, choco, scoop | yes |
| npm | `npm` | yes | winget | yes |
| NuGet | `nuget` | yes | — (detect only) | yes |
| pip | `pip` | yes | — (detect only) | yes |
| pnpm | `pnpm` | yes | winget, choco | yes |
| Poetry | `poetry` | yes | winget, scoop | yes |
| Scoop | `scoop` | yes | — (detect only) | yes |
| uv | `uv` | yes | winget, scoop | yes |
| Windows Package Manager (winget) | `winget` | yes | winget | yes |
| Yarn | `yarn` | yes | winget, choco | yes |

## Developer tools

| Tool | Id | Detect | Providers | Verify |
| --- | --- | --- | --- | --- |
| Android Studio | `android_studio` | yes | winget, choco | — |
| CMake | `cmake` | yes | winget, choco, scoop | yes |
| Docker Desktop | `docker_desktop` | yes | winget, choco | yes |
| Flutter Version Management (FVM) | `fvm` | yes | choco | yes |
| Git | `git` | yes | winget, choco, scoop | yes |
| GitHub CLI | `github_cli` | yes | winget, choco, scoop | yes |
| IntelliJ IDEA | `intellij_idea` | yes | winget, choco | — |
| Make | `make` | yes | choco, scoop | yes |
| Ninja | `ninja` | yes | winget, choco, scoop | yes |
| nvm-windows | `nvm_windows` | yes | winget, choco | yes |
| PhpStorm | `phpstorm` | yes | winget, choco | — |
| Postman | `postman` | yes | winget, choco | — |
| PyCharm | `pycharm` | yes | winget, choco | — |
| Visual Studio | `visual_studio` | yes | winget | — |
| Visual Studio Code | `vscode` | yes | winget, choco, scoop | yes |
| WebStorm | `webstorm` | yes | winget, choco | — |
| Windows Terminal | `windows_terminal` | yes | winget | — |

## Frameworks (25)

Frameworks are documented, not installed by a universal installer. The runtime requirements below are checked against your machine, and the official scaffolding command is shown for each.

| Framework | Ecosystem | Required runtimes |
| --- | --- | --- |
| .NET MAUI | dotnet | dotnet_sdk , windows_sdk |
| Angular | node | nodejs |
| ASP.NET Core | dotnet | dotnet_sdk |
| Astro | node | nodejs |
| Django | python | python |
| Electron | node | nodejs |
| Express | node | nodejs |
| FastAPI | python | python |
| Flask | python | python |
| Flutter | dart | flutter_sdk |
| Kotlin Multiplatform | java | java , gradle |
| Laravel | php | php , composer |
| NestJS | node | nodejs |
| Next.js | node | nodejs |
| Nuxt | node | nodejs |
| Phoenix | elixir | elixir |
| React | node | nodejs |
| React Native | node | nodejs , java , android_sdk |
| Ruby on Rails | ruby | ruby |
| SolidJS | node | nodejs |
| Spring Boot | java | java |
| Svelte | node | nodejs |
| Symfony | php | php , composer |
| Tauri | rust | rust , cmake |
| Vue | node | nodejs |

## Deliberate gaps

These are shown honestly in the UI rather than papered over:

- **TypeScript** is a Node.js package. There is no standalone installer, so DevPilot detects the global `tsc` and links to the Node.js requirement instead of pretending it can install it.
- **JavaScript, C#** as *language* entries have no independent installer; they are detected through their runtimes (Node.js, .NET).
- **pip** has no upstream standalone installer; it ships with Python and is detected, not installed.
- **Visual Studio and JetBrains IDEs** are detected from vendor folders and the registry. System-wide applications are never removed by DevPilot.
- **Docker Desktop** is detected and verified; its own installer handles the VM and service setup, which DevPilot does not orchestrate.
