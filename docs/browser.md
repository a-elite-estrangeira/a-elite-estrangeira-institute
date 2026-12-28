# Browser

**Key judgment:** The surface is subordinate to the backend: it fills exactly its area with no chrome and no information bars, while direction, state and actions live in the backend APIs.

First, the geometry is absolute. An embedded surface fills exactly its area: no old surface behind it, no window on top, no flash on open, no resize border, and no minimize, maximize or close controls. No information or direction bars appear in the interface; what the operator needs to know or do is exposed through the backend, not drawn over the surface.

Second, operation is by element, not by pixel. The operator reads every surface through the element catalog, acts on the identified element, and verifies after acting. Background operation never shows on or disturbs the owner's current desktop, and never resizes, moves or unmaximizes the owner's windows. The tension is inherent: full control of the surface is claimed alongside zero disturbance of the desktop that hosts it, so the burden of proof sits on every background action staying invisible.

**Confidence and gaps:** High confidence in the stated contract; it is specific and internally consistent. The gap is verification: this document declares the behavior but does not itself prove any given surface meets it — owner: the operator, who must verify after acting, surface by surface.
