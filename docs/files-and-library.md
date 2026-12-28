# Files and Library

- `workspace/your_files/` is the owner's file place inside
  the skeleton.
- `workspace/goals/<mission>/files/` holds what a mission
  produces; `hidden_files/` holds its working state.
- The internal file explorer lists allowed roots inside the
  application and refuses paths outside them, non-PDF and
  oversized files where a document is required.
- Every skeleton file is watched by content hash; a file
  that changes outside its governed path is declared.
- Empty folders keep their place with a placeholder file;
  a folder with real content carries no placeholder.
