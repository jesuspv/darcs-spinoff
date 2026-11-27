# darcs-spinoff - Git Subtree Split Mimic for Darcs

Like `git subtree split`, for darcs: some paths of a repo move, with their whole
history, to a new repo of their own. With `--prune` their history also leaves the
parent repo, like `git filter-repo --invert-paths`.

From `darcs-spinoff --help`:

```
darcs-spinoff - git subtree split mimic for darcs, optionally pruning the parent's history

Usage:
  darcs-spinoff [--prune] [--exact-order] [-y|--yes] REPO DEST [PATH...]
  darcs-spinoff --help

PATH: a file or directory at REPO's top level; DEST's name when none is given. Builds in
DEST a new repo, the spinoff, holding the PATHS with their whole history and nothing else
(no tags: REPO's tags are versions of the whole REPO), and takes the PATHS out of REPO.
Everything is built and checked in a temporary directory first (kept if the run fails);
REPO changes only at the end, and only if it got no new patch meanwhile.

Modes:
  default   REPO gets one more patch, "Remove PATHS, spun off to their own repo": every
            hash is kept, and the PATHS' history stays in REPO (clone it with
            darcs clone --lazy to leave that history behind).
  --prune   the PATHS' patches leave REPO's history. Mixed patches (touching the PATHS
            and something else) are split, and a changed patch is a new patch: they,
            every patch depending on them and the tags that contained a PATHS patch get
            new hashes, so other clones of REPO must then be replaced. Asks before
            rewriting REPO when any hash changes (-y, --yes: do not ask), keeps the
            original in REPO.bak-DATE, and appends old -> new hashes to
            REPO/_darcs/spinoff/rehashed.tsv.

Options:
  --exact-order  with --prune, keep the original order of every patch, not only of the
                 tags (one more pull per run of patches the rebase left in order)
  -y, --yes      with --prune, rewrite REPO without asking

The spinoff's patches are REPO's, replayed: same names, authors, dates and comments, moves
and replaces kept, restricted to the PATHS. The PATHS move to DEST as they are, untracked
files included; the spinoff keeps them at the same paths.

Guarantees (checked before REPO changes; exit status 0 only when all hold):
  - spinoff tree == the PATHS of REPO, and the spinoff passes darcs check
  - --prune: REPO's tree == its old tree without the PATHS (tracked files, by exact path)
  - --prune: each tag's tree == the old tag's tree without the PATHS
  - --prune: every patch keeps its date, every tag stays in place (no patch before a
    tag came after it), and with --exact-order every patch keeps its order
--prune also lists its impact on REPO: what the split patches kept outside the PATHS,
file by file, and how many patches get a new hash.

See README.md for how it works, its limits, and darcs gotchas.
```

## Which mode

A spinoff either keeps every hash or removes the PATHS' history, not both:
pruning a mixed patch changes it, and a changed patch is a new patch, as is every
patch rebase moves past it.

|                                | default                         | `--prune`                                   |
|--------------------------------|---------------------------------|---------------------------------------------|
| REPO's hashes                  | all kept, tags included         | mixed patches, their dependents, lost tags change |
| the PATHS' history in REPO     | stays (`darcs clone --lazy` skips it) | gone                                  |
| other clones of REPO           | pull as usual                   | replace them                                |
| use when                       | hashes were published, or size is all that matters | the content must really go (a leaked secret, code under another license) |

Without mixed patches `--prune` splits nothing: only the tags after the first
PATHS patch get new hashes, recreated with their name and date.

## Terms

- **PATHS**: the files and directories to spin off, at REPO's top level (a
  nested path depends on the patch that added its parent directories).
- **mixed patch**: a patch touching the PATHS and something else, split into its
  **PATHS half** and its **other half**.
- **dependents**: the later patches that do not commute past a given patch.
- **untangled**: with `--prune`, a copy of REPO with every mixed patch split,
  so no patch crosses the PATHS' boundary.
- **spinoff**: the new repo in DEST, with the PATHS' patches only, and no tags:
  a darcs tag stands for the whole repo and depends on every earlier patch, so
  REPO's tags would drag REPO's whole history along, and would name versions of
  REPO, not of the PATHS.
- **lost tag**: with `--prune`, a tag that contained one of the PATHS' patches;
  recreated with its name and date.

## How it works

1. **Build the spinoff** by replaying, oldest first, each patch touching the
   PATHS into an empty repo: read its primitive changes in darcs's own format
   (`darcs log -v --machine-readable --hash P`), apply the ones inside the PATHS
   (`addfile`, `adddir`, `rmfile`, `rmdir`, `move` through `darcs move`, `hunk`
   by editing the file, `replace` through `darcs replace`, `binary` by taking the
   file from `darcs show contents --hash P`), then `darcs record --pipe` with P's
   name, author, date and comment. A plain `darcs pull --matches 'touch PATH'`
   from REPO cannot do it: each mixed patch would come whole, with everything it
   depends on, which can be most of REPO.
2. With `--prune`, **untangle** a copy of REPO in a single `darcs rebase`:
   `suspend --hash` the oldest mixed patch (its dependents follow), then for
   each mixed patch P in order, unsuspend P (its suspended dependencies come
   with it), `amend --unrecord` the PATHS half and record it as `NAME [PATHS]`
   with P's date and author; unsuspend the rest at the end. The other half keeps
   P's name, date and author, so the tags still contain it.
3. With `--prune`, **obliterate** the PATHS' patches, newest first, on a copy of
   the untangled repo, then **build the new REPO** in an empty repo,
   walking the original's tags in order: pull the patches of each range, then
   recreate the tag with `darcs tag --pipe` (its original date and author) or
   pull it if it was not lost. Each tag lands after its range, as a changelog
   with version headings needs. Pulling never changes a hash.
4. **Verify** the guarantees listed in `--help`: trees are compared as sorted
   lists of paths and SHA-1 sums, cut by exact path prefix.
5. **Change REPO**, if it got no new patch meanwhile: record the `Remove` patch,
   or (`--prune`, after asking) copy REPO to `REPO.bak-DATE` with
   `cp --reflink=auto`, check that no add, move or remove is pending (those live
   in `_darcs`), and swap in the new `_darcs`, keeping REPO's `prefs`. Then move
   the PATHS to DEST and give DEST the spinoff's `_darcs`. Only `_darcs` is
   swapped, so the files darcs does not track stay where they are.

Without `--prune` run time grows with the number of patches touching the PATHS
(one replay each). `--prune` adds the rebase, which grows with the patches after
the oldest mixed one, and the rebuild, which grows with the size of the history
(each pull reads it). At its peak the temporary directory holds 6 copies of
REPO with `--prune`, 1 without; copies inside it are `cp -a`, so the only
`darcs clone` is the first.

## After the run

- **Other halves** (`--prune`): a change to a file outside the PATHS is never
  split out, even when it only concerns them (a line about them in
  `AGENTS.md`): it stays in REPO. The run lists each other half file by file;
  remove what only concerned the PATHS with a normal patch. Patch messages stay
  as history.
- **The spinoff's shared files**: the spinoff only gets the PATHS. Write what it
  needs from REPO's shared files (the conventions of the root `AGENTS.md`, a
  `boring` entry) as new patches there.
- **Other clones** (`--prune`): they still have the old patches, and a pull never
  removes any: replace them. `_darcs/spinoff/rehashed.tsv` keeps, per line, the
  date, the PATHS, the old and the new hash and the name of every rewritten
  patch, appended run after run, so a hash rewritten twice is followed by
  looking its new hash up again.
- **Undo** (`--prune`): put `REPO.bak-DATE` back. Default mode: unrecord the
  `Remove` patch and move the PATHS back from DEST.
- **The spinoff at its root**: to have a single spun-off directory there,
  `darcs move DIR/* . && darcs record -m "Move DIR to the repo root"` (with
  `shopt -s dotglob` for its dotfiles).

## Limits

Checked before anything is built, unless noted:

- PATHS at REPO's top level only (see Terms), tracked by darcs, and not `_darcs`.
- DEST must not exist, and its parent must be a writable directory on REPO's
  file system: the PATHS move there by rename, which cannot fail halfway.
- Default mode needs a darcs author for the `Remove` patch (`DARCS_EMAIL`,
  `EMAIL`, `_darcs/prefs/author` or `~/.darcs/author`). If recording it still
  fails, the PATHS are moved back and REPO is left as it was.
- `--prune` refuses a REPO with pending changes (adds, moves, removes, replaces,
  setprefs: what `darcs whatsnew` shows beyond plain edits), since they live in
  the `_darcs` it replaces; this one is checked just before changing REPO.
- A `REPO/_darcs.new` left by an interrupted run aborts the run: check it and
  remove it.
- The spinoff and the new REPO keep REPO's patch format (darcs-1, -2 or -3).
- A move across the PATHS' boundary aborts the run.
- So does a patch of the PATHS that darcs marks as conflicting or duplicate (old
  merges): replaying it would apply its change twice.
- `--prune` only: a mixed patch whose dependents include such patches aborts,
  since rebase cannot replay them; a PATH that was in the repo's first patch
  usually hits this, since every later patch depends on it, and the spinoff is
  still possible without `--prune`. So does a mixed patch whose name is not
  unique in REPO: rebase selects patches by name. Both are checked before the
  rebase.

## Darcs gotchas behind the code

- `-p` / `--match` in `suspend` and `obliterate` only see patches after the last
  tag; `--hash` searches the whole history.
- Suspended patches get new hashes, so `--hash` cannot find them: select them
  with `--match 'exact "NAME"'`. Patches are tracked by (author, date, name)
  across rebase.
- `rebase unsuspend` and `amend` stamp today's date unless given `--keep-date`.
- Each patch by another author asks `You're not AUTHOR! ... anyway?`: `yes` on
  stdin.
- Tags depend on every earlier patch: suspending an old patch suspends every
  later tag.
- `darcs optimize reorder` only cleans the latest tag.
- `rebase unsuspend` of patches with `duplicate='true'` or `conflict='true'` in
  their XML summary fails with `We have conflicts!` and leaves conflict markers
  in the working tree. `darcs obliterate --dry-run --xml-output --hash P` lists
  P's dependents in a second or two, which is how the run checks beforehand.
- `darcs add --boring` writes each add twice into the pending patch (darcs
  2.18.5), and the recorded patch is broken (`darcs check`: `Found broken
  patches`). The spinoff is built with an empty `boring`, REPO's copied after.
- `darcs log -v --machine-readable` gives a patch's primitives in darcs's own
  format (paths with `\32\` for spaces, comments inside the `[...]` header), but
  without binary contents; darcs-3 adds a `hash N ...` line before each
  primitive. `DARCS_DONT_ESCAPE_ANYTHING=1` keeps lines as they are. `darcs diff`
  goes through the user's diff command and is no use for this.
- `darcs log --xml-output`: a fresh clone prints `Creating a patch index` to
  stdout first, comments may hold unescaped control chars (a NUL), and file
  arguments resolve against the cwd, not `--repodir`. `darcs show tags` takes no
  `--repodir`.

# Installation

I would encourage you to install the command with
[`nix`](https://nixos.org/download/), and nix flakes in particular. In this way,
you can run it with `nix run github:jesuspv/darcs-spinoff` or use [Home
Manager](https://github.com/nix-community/home-manager) nixpkgs overlays to have
it installed in your home, for instance.

Otherwise, copy the self-contained script `darcs-spinoff` to some directory in
your `$PATH` and confirm you have `bash`, `coreutils`, `darcs`, `diffutils`,
`grep`, `sed` and `python3` installed before running.
