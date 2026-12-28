# Browser

Embedded surfaces fill exactly their area: no old surface
behind, no window on top, no flash on open, no resize
border, no minimize/maximize/close, and no information or
direction bars in the interface. Direction, state and
actions live in the backend APIs.

The operator reads every surface through the element
catalog and acts by element, not by pixel, verifying after
acting. Background operation never shows on or disturbs
the owner's current desktop, and never resizes, moves or
unmaximizes the owner's windows.
