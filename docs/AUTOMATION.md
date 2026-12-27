# Automation Authority

What runs automatically, what needs pre-authorization, and what requires a human.

Automated without human: classification, severity, enrichment, correlation, export.
Automated with pre-authorization: revocation request for critical severity.
Human required: incident declaration, external notification, legal hold, mode change.

Every automated action is logged, reversible where the action allows reversal, and measured for false positives.

Interface and automation decisions run server-side in Elixir; the client only sends intent, and app.js is the only client script file.

## Surface Automation

Every website the institute opens is a machine to be operated, not a page to be looked at.

- Sense first: before acting, map the surface. Which surface it is (mission control, telegram, institute page), what is loaded and visible, and how many elements exist in how many types (buttons, links, inputs, forms, dialogs, tabs, menus, grids, trees and the rest of the element taxonomy). Mission Mode reports this map when it starts, on any surface.
- Act by element, not by pixel: target elements by role, label and state, the way an operator reads the screen. Coordinates are the last resort.
- Verify after acting: read the surface again and confirm the state changed as intended before claiming success. A click without a verified effect is not done.
- Events carry their parameters in the message itself when no operator is on the other side, so a surface can run a saved sequence with itself and report each step.
- Saved events live in their own tab: run, edit or delete. Starting a mode shows only the zeroed setup.
- One build at a time: hold while a build runs, monitor to completion, then test on the reopened application.

## Element Catalog

The operator reads every surface through one catalog: 105 element
types in 18 families and 9 axes.

- Roles (37): button, cell, checkbox, column, combobox, container,
  contextmenu, datetime, desktop, form, grip, host, indicator, link,
  list, listitem, menubar, menuitem, numberpicker, picture,
  progressbar, radiobutton, row, scrollbar, separator, slider,
  statusbar, table, tabpage, tabpagelist, text, tittlebar, toolbar,
  tooltip, tree, treeiem, element.
- Technology families: CEF, Delphi, Flex, Java, Mobile, MSAA, Office,
  Qt, RawText, SAP, UIA, Web, Win32, WinForms, WinForms.Core, WPF,
  WPF.Core.
- Axes (9): child, descendant, descendant-or-self, ancestor,
  ancestor-or-self, parent, self, preceding-sibling, following-sibling.
- HTML and input aliases map page markup onto roles; ARIA roles map
  onto the same roles. One taxonomy for institute pages, embedded
  surfaces and native windows.

## Operator Tool

The external prototype is the operator's hand. It senses, acts and
verifies; a click without a verified effect is not done.

- spy: map the current surface by role, with actionable elements,
  names, visibility and rectangles.
- find / act: locate by role and name, act with a real mouse, then
  read the surface again and report whether it changed.
- path: the ancestor chain of an element, root to target.
- heal: when the exact name fails, ranked candidates by role, name
  tokens and PT/EN synonyms. Ask in one language, find in the other.
- heal_image: find a template image on screen by luminance match,
  pure standard library, with score, rectangle and center.
- record / replay: record clicks and keys as event steps; replay
  them with verification after each step.
- watch: live surface diffs while a task runs, no polling by hand.
- desktop / desktop_find / desktop_act: native windows through the
  UIA tree. List windows, find an element by name, invoke it through
  its pattern and verify.
- catalog: the full element catalog, no page required.

The same commands are exposed as tools to the operator model, so a
mission can sense, act and verify without disposable scripts.

## Mission Events

- Mission Mode is global: it reports the surface it stands on, the
  element map and whether the operator is loaded, on any surface.
- Event setup starts zeroed: objective, marker, max cycles. Nothing
  inherited, nothing prefilled.
- Arming sends step 1. Each answer carrying the marker advances the
  event and sends the next step; a draft in the answer becomes the
  next step's draft. The event runs by itself until it closes.
- Saved events live in their own tab: run, edit, delete.
- With-self surfaces carry the parameters in the message itself; the
  own echo is recognized and the event advances without an operator
  on the other side.
- Watchdog: if an answer does not return in 90 seconds, the event
  declares itself recovering and resends the same step, up to 5
  retries with a visible counter. A stall never kills a mission in
  silence.
- Live persistence: an armed event survives reload, navigation and
  application restart, resuming at the same step. Only an explicit
  stop, a chat reset or a block ends it.

## Windows Operation

The same cycle runs on the native desktop: sense through the UIA
tree, act by element, verify on disk.

- Open the file manager at a known folder; find the window by name
  and class before touching anything.
- Create through the interface (ribbon New item, Text Document),
  then confirm the file exists with name, size and timestamp.
- Rename by selecting the item in the UIA tree, F2, type, Enter;
  confirm the new name on disk after each rename.
- Known limits, learned by operating: the Explorer context menu does
  not appear in the UIA tree; ribbon buttons carry no accessible
  name, so coordinates read from a screenshot are the fallback; a
  modal dialog blocks the surface and must be closed first.

## Provisioning

The surface is fixed before it is operated. `tools/provisioning/provision.ps1`
makes a Windows machine deterministic for automation:

- Explorer: file extensions visible, opens at This PC, ribbon
  expanded, same view every run.
- `.txt` association reported, never forced over a user choice, so no
  "Application not found" modal blocks a cycle.
- Operator environment variables guaranteed.
- Visual effects and toasts off: UIA rectangles and screenshots
  settle instantly, nothing steals focus mid-cycle.
- Idempotent: each step checks current state, applies only what
  differs, logs CHANGED or OK. A second run changes nothing.
  Installs nothing, removes nothing, touches no network and no
  startup entries. Every value is per-user and reversible.

Run it, then operate: sense, act, verify on the same map every time.

## Surface Events

A saved event can carry surface steps instead of only a prompt.
The Downloads cycle is the first: open the folder, create a text
document, rename it three times, close the own window.

- Steps are data, executed by the operator tool
  (`surface_run`), never by the panel. Allowed actions only:
  open a known folder, create a text document, rename, close the
  window the event opened. Names are plain `.txt` basenames;
  anything else is rejected before anything runs.
- Sense, act, verify per step: the window is found in the UIA
  tree, the item is selected in the tree and renamed with F2
  typing only the base name (extensions stay untouched), and each
  create and rename is confirmed on disk before the next step.
- The run reports back in the panel: total time, each step with
  its time and verification, and the final file. A failed step
  stops the event and says exactly where.
- Saved events live in the Events tab with Run, Edit and Delete.
  The Downloads cycle is seeded once; deleting it keeps it deleted.

## Installation Image

`tools/iso/` holds the prepared place for a future customized
installation image: an unattended answer file (pt-BR, no
interactive OOBE, local operator account, no stored password)
that calls the provisioning script at first logon, plus the
build and virtual-machine test recipe. No image, binary or secret
ever enters the repository; the provisioning script remains the
intelligence and the image only the vehicle.
