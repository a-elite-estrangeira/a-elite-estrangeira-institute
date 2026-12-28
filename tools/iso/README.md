# Installation image

Prepared place for a future customized Windows installation image.
Nothing here builds or contains an image yet; this folder holds the
answer file and the recipe so the image can be produced later
without redesigning it.

## What goes in

- The original installation media, unmodified except for the answer
  file at the root: `autounattend.xml` from this folder.
- `tools/provisioning/provision.ps1`, copied to
  `C:\institute\tools\provisioning\provision.ps1` on the target (for
  example through `$OEM$\$1\institute\tools\provisioning\` in the image
  layout). The answer file calls it at first logon.
- The institute itself, installed after provisioning, the same way
  it is installed today.

The answer file: pt-BR locale and keyboard, unattended disk layout
(EFI + MSR + system), no interactive OOBE, one local administrator
account named `operator` with no password stored in the file, and
the provisioning script as the only first-logon command. The
intelligence stays in the provisioning script, which is idempotent
and reversible; the image is only the vehicle.

## What never goes in

- Secrets, tokens, passwords, keys or certificates.
- Browser profiles or session data.
- Personal files, course material or backups.
- A product key. Activation stays with the machine owner.

## How to build (later, on Windows)

1. Extract the original ISO to a working folder outside the repo.
2. Copy `autounattend.xml` to the root of that folder.
3. Copy `tools/provisioning/provision.ps1` into
   `$OEM$\$1\institute\tools\provisioning\` inside the working folder.
4. Rebuild a bootable ISO with `oscdimg` from the Windows ADK
   (UEFI boot entry `efi\microsoft\boot\efisys.bin`), writing the
   output outside the repo. `*.iso` and the build output folder are
   gitignored here.

## How to test before installing

1. Boot the image in a virtual machine with a blank virtual disk.
2. Confirm setup runs without questions, lands on a logon for the
   local `operator` account, and asks to set its password.
3. Log on and confirm the provisioning ran: extensions visible,
   Explorer opens at This PC, a second manual run of
   `provision.ps1` reports zero changes.
4. Only after the virtual machine passes, consider real hardware.
   A wrong answer file can leave a machine without boot or network,
   so the image never touches the production machine first.
