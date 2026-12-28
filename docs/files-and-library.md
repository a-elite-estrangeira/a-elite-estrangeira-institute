# Files and Library

**Key judgment:** Every file has a governed home and a watched hash: the owner's place, the mission's place and the working state are separated, and any change outside its governed path is declared.

First, the homes. `workspace/your_files/` is the owner's file place inside the skeleton. `workspace/goals/<mission>/files/` holds what a mission produces; `hidden_files/` holds its working state. Produced documents and working state never share a folder.

Second, the gate. The internal file explorer lists allowed roots inside the application and refuses paths outside them, and refuses non-PDF and oversized files where a document is required.

Third, the watch. Every skeleton file is watched by content hash; a file that changes outside its governed path is declared. Empty folders keep their place with a placeholder file; a folder with real content carries no placeholder — the placeholder itself is a truthful signal of emptiness, removed the moment it would lie.

**Confidence and gaps:** High confidence in the layout and refusal rules as stated. The gap is coverage: whether the hash watch in fact spans every skeleton file at all times — owner: the operator, through the filesystem watch.
