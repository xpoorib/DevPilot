# Vendored SQLite amalgamation

`sqlite3.c` and `sqlite3.h` are the unmodified SQLite 3.54.1 amalgamation.

## Why these files are committed

`sqlite3_flutter_libs` compiles `sqlite3.dll` for Windows, but its
`windows/CMakeLists.txt` obtains the source with:

```cmake
FetchContent_Declare(
  sqlite3
  URL https://sqlite.org/2026/sqlite-autoconf-3520000.tar.gz
)
FetchContent_MakeAvailable(sqlite3)
```

That download runs at **CMake configure time**, before a single line of DevPilot
compiles. It requires an outbound TLS connection to `sqlite.org` on whatever
machine runs `flutter build windows`. Networks that reset the TLS handshake —
corporate proxies, TLS inspection middleboxes, restrictive egress policies —
fail the whole build with a `CUSTOMBUILD`/`MSB8066` error that names a download
step and nothing about the application. Cold caches make it reproducible;
`build/` survives a `flutter clean` only by accident.

Committing the amalgamation removes the network from the build entirely.

## Provenance

| Field | Value |
| --- | --- |
| SQLite version | 3.54.1 |
| `SQLITE_SOURCE_ID` | `2026-10-16 14:45:20 555e07ef33f69a0957d24d8e555b702464a131d6f1607f4c3c1e4551e8e6ca76` |
| Obtained from | `better-sqlite3@13.2.0` (`deps/sqlite3/`), npm registry tarball |
| `sha256(sqlite3.c)` | `75a4760a7b9727a4c4c877aec92eacf39e52a8f2921ce00bd33be6d3a8e8e254` |
| `sha256(sqlite3.h)` | `d6c84557261893439b341d2e6c35187ae3ea24fbfd843ad94616f72d89242b8c` |

The upstream download from `sqlite.org` is the same amalgamation; it cannot be
fetched from this environment, so a downstream package that ships it verbatim
was used instead. The `SQLITE_SOURCE_ID` above is the authoritative identity —
it is embedded by SQLite's own amalgamation tool and can be checked against
<https://sqlite.org/src/info/555e07ef33f69a09>.

To update: replace both files from a new amalgamation, update every row of the
table above, and re-run `flutter build windows --release`.

## Compile options

The plugin's `windows/CMakeLists.txt` applies its own `target_compile_definitions`
to the `sqlite3` target it creates, so the feature set (`FTS5`, `RTREE`,
`DBSTAT`, `SQLITE_DQS=0`, …) is unchanged from the upstream build. This
repository only supplies the source; it does not alter the plugin's options.

## Which URL the plugin asks for

The plugin's requested URL moves with its own minor releases:

| `sqlite3_flutter_libs` | URL |
| --- | --- |
| 0.5.24 | `sqlite.org/2024/sqlite-autoconf-3460000.tar.gz` |
| 0.5.26 | `sqlite.org/2024/sqlite-autoconf-3470000.tar.gz` |
| 0.5.42 | `sqlite.org/2026/sqlite-autoconf-3520000.tar.gz` |

That is why `pubspec.lock` is committed. With only `^0.5.24` in `pubspec.yaml`,
every fresh `flutter pub get` resolves to the newest 0.5.x, and the amalgamation
being compiled can change — along with the download URL — with no change to this
repository. `pubspec.lock` pins the plugin so a build is reproducible.

Because the override below bypasses the download, the version the plugin *asks*
for no longer has to match the version compiled here. SQLite keeps backwards
compatibility within a major series, and this tree is on 3.54.1, which is newer
than every URL in the table above.

## Licence

SQLite is in the public domain — <https://sqlite.org/copyright.html>. No
attribution is required and none of its terms conflict with this project's MIT
licence. The notice is recorded here because a bare `sqlite3.c` in a source tree
invites the question.
