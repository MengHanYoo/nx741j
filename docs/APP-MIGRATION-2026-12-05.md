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

## Second revision: real first-boot transaction

The first revision removed only `RoleUserMigration.plist` and prefilled
IconState. The real device still showed six apps. The postboot snapshot already
contained an old LaunchServices csstore and completed migration state, so
changing only the icon list could not trigger installation.

The second revision starts from the correct root rebuilt from the original
IPSW:

```text
ec2afaeb60e545c657417a138bb0ecfba06d6466ce3639b56d9a5432ad35ecf4
```

Before boot, the image has no `com.apple.migration.plist`, DataMigration or
MobileInstallation completion state, MobileContainerManager migration status,
LaunchServices csstore, SettingsStore, icon cache, or IconState. The 32 staged
apps remain present, and both missing Application container roots are created.

This forces:

```text
DataMigration
  -> MobileInstallation / SystemAppMigrator
  -> staged app installation
  -> data container creation
  -> LaunchServices rebuild
  -> SpringBoard IconState rebuild
```

Second candidate:

```text
E:\default-workspace\z80u-collect\iosroot-artifacts\iosroot-NX741J-20H392-firstboot-20261205.img
bytes   17,179,869,184
SHA-256 798c1ef95663bcbcaa44a7a41541cf6f342e98bcd1b677402d2bc3f71eca9b15
```

The 39-extent write completed with every readback matching; report:

```text
out/proven-route/root-extent-write-20261205-132833/report.json
```

First boot must be allowed to finish DataMigration, app installation, and
LaunchServices construction. A still-old Home Screen immediately after reset is
not a valid failure condition.

## Fourth revision: close the MIIsBuildUpgrade erase-install branch

The third revision still assumed that removing every MobileInstallation state
file would force migration. Disassembly of the shipped iOS 16.7.16 binaries
shows a different gate:

```text
MIIsBuildUpgrade
  true                    -> System App Migration is complete
  false, DMIsMigrationNeeded true
                          -> System App Migration is not complete
  false, DMIsMigrationNeeded false
                          -> record current build and mark complete
```

The historical device log confirms the erase-install branch:

```text
MIIsBuildUpgrade: Did not find last build info; we must be upgrading from pre-8.0 or this is an erase install.
MIRecordCurrentBuildVersion: Recorded current system version as 20H392
-[MISystemAppMigrationState init]: System App Migration is complete.
```

Deleting `LastBuildInfo.plist` and `MigrationInfo.plist` therefore makes
MobileInstallation declare completion before the DataMigration sentinel can
affect system-app installation. The fourth revision starts from the original
IPSW-derived base and restores both records for the current build:

```text
ProductBuildVersion = 20H392
FullVersionString   = Version 16.7.16 (Build 20H392)
```

It also retains the valid third-revision conditions:

```text
private/var/datamigrator/migrate                  present, 501:501, 0644
private/var/mobile/Containers/Data/Application    present, 501:501, 0755
private/var/containers/Bundle/Application         present, 501:501, 0755
RoleUserMigration.plist                           absent
LaunchServices/lsd/IconState state               absent
staged_system_apps                               32
```

Candidate:

```text
E:\default-workspace\z80u-collect\iosroot-artifacts\iosroot-NX741J-20H392-migration-gated-20261205.img
bytes   17,179,869,184
SHA-256 b5f97652fc0a631ead5e586adf6da9a8dbdebd5eeabb080bfd81df90f1765d61
```

Offline gates passed:

```text
fsck.hfsplus -f -y: The volume iOSRoot appears to be OK.
sbin/launchd: 12370e5ee35bf28ae479b6c4b4455f4f4693ab803e37c5eb3032537c18cac61c
fresh-start verifier: PASS
current_build: 20H392
LastBuildInfo.plist: 20H392
MigrationInfo.plist: 20H392
transition sentinel: present, 501:501, 0644
Bundle/Application: present, 501:501, 0755
mobile/Containers/Data/Application: present, 501:501, 0755
LaunchServices state: removed for boot-time rebuild
IconState.plist: absent
```

The write surface remains the fixed 39 `userdata` extents. It does not modify
`boot_a`, efisp, or GPT. An earlier attempt disappeared from 9008 before
Sahara started; after the device was returned to 9008, the fourth revision was
successfully written.

### Fourth-revision device evidence

```text
report        E:\default-workspace\z80u-collect\repos\UniXNU-nx741j\out\proven-route\root-extent-write-20261205-142422\report.json
report SHA256 BD85FB186BC66A04072FAB1098B84C48EB2955FE7BB7DA3EBD817502D8AAB561
status        verified
extent_count  39
hfs_signature HX
reset         true
```

The report records a source-range SHA-256 per extent. All 39 extents have
separate program and verify output, and every program/verify error stream is
empty. This proves that the write surface and readback checks passed.

It does not prove that first-boot migration completed. Audit the device after
allowing 20-35 minutes: verify that the datamigrator sentinel was consumed,
`Bundle/Application` contains at least 32 installation results,
LaunchServices was rebuilt by `lsd`, and SpringBoard generated a new
`IconState.plist`. Do not call migration a failure before 40 minutes merely
because an old-looking Home Screen lacks icons.
