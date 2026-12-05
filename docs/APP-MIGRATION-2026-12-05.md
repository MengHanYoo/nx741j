# NX741J built-in app migration fix (2026-12-05)

## Symptom

The device booted iOS 16.7.16/20H392, but only Photos, App Store, Phone,
Messages, Safari, and Settings appeared on the Home Screen. The root volume
contained the other apps.

## Read-only evidence

The current device root was read back through all 39 pinned userdata extents:

```text
out/proven-route/postboot-correct-hfs-20261205-125339.img
SHA-256 c70b0f22a133d693227313f6fa1405074f9714a4d2674a2ce012226b0d4da8e7
```

Inventory:

| Item | Count |
|---|---:|
| Application bundles under `/Applications` | 142 |
| `private/var/staged_system_apps` | 32 |
| `/System/Library/AppPlaceholders` | 32 |
| User data containers | 129 |
| Bundle containers | 0 |

All 32 staged bundle identifiers exist in LaunchServices, but they point at
system placeholders rather than installed executable bundles.

Both the original root seed and the previously successful
`iosroot-GOLDEN.img` lack:

```text
private/var/containers/Bundle/Application
private/var/containers/Data/Application
```

After first boot, `RoleUserMigration.plist` incorrectly made installd report
`System App Migration is complete`. No staged app was migrated.

## Repair

The working copy came from the current, correct postboot root snapshot. It did
not use `iosroot-GOLDEN.img` as a build input.

Changes:

1. Create both missing Application container directories as UID/GID 501,
   mode 0755.
2. Remove `private/var/installd/Library/MobileInstallation/RoleUserMigration.plist`.
3. Add the 32 staged bundle identifiers and Camera to `IconState.plist`.

Candidate:

```text
E:\default-workspace\z80u-collect\iosroot-artifacts\iosroot-NX741J-20H392-apps-20261205.img
bytes   17,179,869,184
SHA-256 5c824af192420c87d1c1c2b88a61c98e18fccd0061a1188c79ec652fd9160cde
```

Pre-write gates passed for HFS repair, the pinned launchd hash, both container
directories, all 32 staged apps, all 33 required icon identifiers, and removal
of the migration marker.

## Device write

Only the 39 pinned `userdata` extents were written. `boot_a`, efisp, GPT, and
regions outside the extent table were not changed.

```text
report   out/proven-route/root-extent-write-20261205-131119/report.json
extents  39/39 readback match
HFS      HX
reset    ACK
status   verified
```

The device has reset into iOS. The next boot should re-run staged system app
migration.

## Acceptance

Confirm that the new Home Screen pages contain Calculator, Camera, Maps, Mail,
Notes, Contacts, and the other staged apps, then confirm that each app can
launch.

If icons appear but an app exits immediately, perform a read-only root capture
and inspect
`private/var/installd/Library/Logs/MobileInstallation/mobile_installation.log.0`
and the Bundle container count. Do not change `boot_a` for this failure class.

## Repository tools

```text
scripts/with-postboot-root.sh
scripts/inspect-postboot-root.sh
scripts/inspect-app-migration.py
scripts/prepare-system-app-migration.py
scripts/repair-app-icon-state.py
scripts/verify-app-installation.py
scripts/host/read-iosroot-extents-9008.ps1
```
