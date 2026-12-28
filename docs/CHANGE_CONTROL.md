# Change Control

- Every change is verified before it is claimed:
  compile clean, tests passing, visual check when
  the change is visual.
- Changes sync to the owner's machine file by file,
  each file verified by content or hash at the destination
  as it seats, with the exact list reported. A sync that
  answers ok without writing is caught on that file, not
  at the build. The build only pushes against verified rings.
- Renames update every layer and remove the old name
  everywhere; no residue.
- Decisions the owner leaves pending stay pending;
  they are not decided by automation.

- Skeleton change is known by content hash: the watch
  declares created, changed and removed files, and a
  change outside its governed path is a declared
  divergence. Empty folders keep a placeholder file; a
  folder with real content carries none.
