# Working on JustViewMD

Notes for anyone (or anything) changing this repository.  The rules below are
the ones that are easy to get wrong.

## Commits and pushing

- Commit and push **straight to `main`**.  No feature branches, no pull
  requests.
- Show `git status` and the staged diff before committing: there is no review
  gate afterwards.
- **Nothing that names an AI tool.**  No `Co-Authored-By` trailer, no
  "Generated with ..." footer in a commit message, no AI tool listed in
  `CONTRIBUTING` or `AUTHORS`.  Commits carry the author's own name and email
  only.

## Releases

- A release is a tag `X.Y` with **one asset: `JustViewMD.exe`**.  The build
  keeps the version in its own file name - `dist\JustViewMD_vX.Y.exe` - so one
  build can be told from another, and the upload renames it to `JustViewMD.exe`.
  A release is replaced by dropping the new file over the old one: the name never
  changes, so Windows keeps its "Open with" entry and the user's default-app
  choice.  The executable is not committed to the repository - `dist/` is ignored
  and the release is the record of a build.
- The tag, the version in the file properties and the version the title bar shows
  all have to agree.  They do because they come from one place:
  `project(JustViewMD VERSION X.Y ...)` in `CMakeLists.txt`.  CMake writes that
  out to `version_generated.h`, which `src/app.rc` (the resource version),
  `src/main.cpp` (the title bar, the Options menu and the update check) and the
  target's `OUTPUT_NAME` all use.
- **The version bumps itself, but only when the program changed.**  `build.bat`
  runs `tools/bump-version.ps1`, which moves the last number in that line when
  the content of `src\`, `assets\` or `CMakeLists.txt` differs from the
  fingerprint in `.version-stamp` - written after the last successful build -
  and leaves it alone otherwise.  So a README edit, a build-script edit, a
  touched file, a fresh clone or a deleted `build\` never bumps it;
  `--keep-version` rebuilds the number already there and `--version X.Y` sets it
  outright, and a `--debug` build never bumps.  Bumping a release is a build, a
  tag and the upload of the file in `dist\`, never a hand edit of the number.
  (A bare `cmake --build` builds whatever number the file holds; releases go
  through `build.bat`.)  The leading digit moves only when the user asks for it.
- The version is two numbers.  `tools/bump-version.ps1` also accepts three, so a
  project that already carries a patch number keeps working, but a build here
  bumps the minor one.  `.version-stamp` is written by the build, never
  committed, and must stay at the project root rather than in `build\`.
- The update check reads `releases/latest` of `finnuen/JustViewMD`, so a release
  has to be published (not a draft) before the application can see it.  Release
  tags are `X.Y`, and the title is `JustViewMD vX.Y`.

## Building

- MinGW-w64 (GCC) and MSVC are both supported: `build.bat` on Windows, or
  `cmake -B build` + `cmake --build build`.
- The only dependencies are the Windows SDK and the Microsoft Edge WebView2 SDK,
  which CMake fetches.  Do not add a third-party library that has to be shipped
  beside the executable: the program is one `.exe` on purpose, and it must keep
  linking nothing but system DLLs.
- **Build-only verification.**  Compiling is the check that is expected here;
  the GUI is smoke-tested by hand.

## The pieces worth knowing before touching them

- The page never talks to the network.  `assets/` is served from
  `https://app.local`, pictures are fetched by the host and served from
  `https://cache.local`, and the update check is a host request too.  Any new
  feature that needs the network belongs in the host, not in `assets/`.
- Settings and the session live in `%LOCALAPPDATA%\JustViewMD\settings.ini`,
  written atomically.  Nothing goes in the registry: the registry is only ever
  *read* to migrate options from releases that predate the settings file.
  The session is restored on every start; there is no option for it, and the
  `keepOpenedFiles` line older releases wrote is ignored.  `untitledCount` is
  the next number in the `Untitled.md`, `Untitled_2.md`, ... series; it is
  written as soon as a new tab takes a name, so closing a tab or restarting
  never reuses one.
- Unsaved buffers live in `%LOCALAPPDATA%\JustViewMD\unsaved`: one text file per
  dirty tab plus an `index.txt`, written from the snapshot the page already
  sends (every two seconds, and on tab switch, blur and hide) and again from
  the text the page reports when the window closes.  Closing the window asks
  nothing and keeps those copies, so the next start reopens them as dirty tabs,
  whatever the file type.  Save, reload and closing the tab with "No" delete
  the copy; deleting goes through the Recycle Bin, never `DeleteFileW`.
  `LoadDraftIndex()` must run before anything writes the index, and a new `Tab`
  field that names its draft must be copied in `CloseOthersFlow` like the rest.
- A tab is named by index between page and host, and the two lists are not
  always the same shape for a moment: the host drops a tab, and the page has
  not read the `tabs` message yet.  A snapshot the page queued while a prompt
  was up - it posts one when it loses focus - would then be written to whatever
  tab sits at that index, one document's text into another's buffer.
  `SendTabList()` therefore carries a `generation`, and `dirty` and `snapshot`
  repeat it; the host drops any that does not match.  Keep that on both sides
  when a new message names a tab by index.
- Nothing in the program deletes a cached picture.  The Options menu reports how
  much is cached and opens the folder; what stays and what goes is the user's
  decision in Explorer.
- The update check must never interrupt.  It runs in the background when the
  window opens and reports itself only in the Options menu; a toast is shown
  only when the user asked for the check.
- Two icons, never swapped: `IDI_APPICON` (101) is the first icon group in the
  file and is what Explorer shows for the executable itself, `IDI_DOCICON` (102)
  is the sheet marked `.MD` and belongs to the documents.  Windows takes a
  document's icon from the registration it resolved the handler through, and an
  "Open with" entry is keyed by the executable's file name - which a development
  build carries the version in, and older releases did - so
  `RefreshDocumentIcons()` in `src/main.cpp` rewrites the icon of the ProgID and
  of every `Applications\JustViewMD*.exe` entry on each start.  Keep that call:
  without it a rename sends `.md` files back to the app badge.
